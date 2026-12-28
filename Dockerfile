FROM ruby:4.0-slim AS base
WORKDIR /app

FROM base AS build
ENV BUNDLE_WITHOUT=development:test
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libffi-dev libpq-dev zlib1g && rm -rf /var/lib/apt/lists/*
COPY Gemfile Gemfile.lock ./
RUN bundle install && bundle clean --force
COPY script/remove_default_json.rb script/remove_default_json.rb
RUN ruby script/remove_default_json.rb
COPY . .
RUN ruby test/container_json.rb && bundle exec ruby test/container_json.rb
RUN bundle exec rubocop --force-exclusion
RUN CCI_CONFIG_FILE=/app/config/build.yml bundle exec rails assets:precompile

# Copy only runtime gems, including their compiled native extensions.
FROM build AS runtime-gems
RUN BUNDLE_WITHOUT=development:test:build bundle clean --force

FROM base AS runtime
ENV BUNDLE_WITHOUT=development:test:build
RUN apt-get update && apt-get install -y --no-install-recommends libpq5 libffi8 zlib1g && rm -rf /var/lib/apt/lists/*
COPY --from=runtime-gems /usr/local/bundle /usr/local/bundle
COPY --from=build /app /app
# The fresh Ruby base has its own default JSON files; clean this stage too.
RUN ruby script/remove_default_json.rb
RUN useradd --create-home --uid 10001 certui && mkdir -p tmp log && chown -R certui:certui /app
# Refresh OS security updates in a late layer to preserve cached gems and assets.
# The release workflow changes this argument on every attempt.
# Debian marks login as Protected. Permit its intentional removal only after
# checking that APT's complete removal plan contains exactly these two packages.
# Strip SUID/SGID bits in this same layer after updates can restore them.
ARG OS_PACKAGE_REFRESH=local
RUN echo "Refreshing OS packages for ${OS_PACKAGE_REFRESH}" && \
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends && \
    apt-get --simulate purge mount login > /tmp/cci-removal-plan && \
    awk '/^(Remv|Purg) / {print $2}' /tmp/cci-removal-plan | sort > /tmp/cci-removal-packages && \
    printf 'login\nmount\n' | diff -u - /tmp/cci-removal-packages && \
    DEBIAN_FRONTEND=noninteractive apt-get purge -y --allow-remove-essential mount login && \
    rm /tmp/cci-removal-plan /tmp/cci-removal-packages && \
    rm -rf /var/lib/apt/lists/* && \
    find / -xdev -type f -perm /6000 -exec chmod a-s {} +
# Keep changing release metadata after the expensive build layers.
ARG APP_VERSION=development
ARG APP_REVISION=unknown
ARG APP_BUILD_TIME=unknown
ARG APP_SOURCE=https://github.com/c8m6/cci-ui
ENV APP_VERSION=${APP_VERSION} \
    APP_REVISION=${APP_REVISION} \
    APP_BUILD_TIME=${APP_BUILD_TIME}
LABEL org.opencontainers.image.version=${APP_VERSION} \
      org.opencontainers.image.revision=${APP_REVISION} \
      org.opencontainers.image.created=${APP_BUILD_TIME} \
      org.opencontainers.image.licenses="AGPL-3.0-or-later" \
      org.opencontainers.image.source=${APP_SOURCE}
USER certui
RUN ruby test/container_json.rb && bundle exec ruby test/container_json.rb && bundle exec ruby test/container_runtime.rb
EXPOSE 3000
CMD ["ruby", "bin/start"]
