# frozen_string_literal: true

require "test_helper"
require "yaml"

class ComposeSecurityTest < ActiveSupport::TestCase
  {
    "compose.yml" => %w[web indexer migrate],
    "compose.production.yml" => %w[web indexer migrate],
    "compose.full.yml" => %w[web indexer migrate],
    "compose.ci.yml" => %w[app],
    "script/screenshots/compose.yml" => %w[web puppetdb]
  }.each do |file, names|
    test "#{file} restricts every application service" do
      services = YAML.safe_load_file(Rails.root.join(file), aliases: true).fetch("services")
      names.each do |name|
        service = services.fetch(name)
        context = "#{file}: #{name}"
        assert_equal ["ALL"], service.fetch("cap_drop"), context
        assert_empty Array(service["cap_add"]), context
        refute service["privileged"], context
        assert_includes service.fetch("security_opt"), "no-new-privileges:true", context
      end
    end
  end
end
