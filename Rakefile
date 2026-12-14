# frozen_string_literal: true

require_relative "config/application"

# Production images omit the build group; database tasks must still load.
if Gem.loaded_specs.key?("rubocop")
  require "rubocop/rake_task"
  RuboCop::RakeTask.new
end

Rails.application.load_tasks
