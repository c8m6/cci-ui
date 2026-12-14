# frozen_string_literal: true

# Default gems also install files outside their gem directory.
# Preserve the locked JSON gem while removing the bundled implementation.
require "json"
require "rbconfig"
require "fileutils"

active = Gem.loaded_specs.fetch("json")
abort "Expected a patched, separately installed JSON gem" if active.default_gem? || active.version < Gem::Version.new("2.19.2")
Gem::Specification.select { |spec| spec.name == "json" && spec.default_gem? }.each do |spec|
  paths = RbConfig::CONFIG.values_at("rubylibdir", "rubyarchdir").uniq.flat_map do |directory|
    [File.join(directory, "json.rb"), File.join(directory, "json")]
  end
  paths.push(spec.full_gem_path, spec.extension_dir, spec.cache_file, spec.loaded_from)
  abort "JSON implementations share storage" if paths.any? do |path|
    [active.full_gem_path, active.extension_dir].any? { |kept| kept == path || kept.start_with?("#{path}/") }
  end
  paths.each { |path| FileUtils.rm_rf(path, verbose: true) }
end
