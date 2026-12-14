# frozen_string_literal: true

# Run inside a started container, where the runtime applies the security policy.
# Image builds cannot assert the deployment's capability bounding set.
status = File.read("/proc/self/status").lines.to_h { |line| line.strip.split(/:\s*/, 2) }
abort "Expected the unprivileged certui UID" unless Process.uid == 10_001
abort "Privilege escalation is not disabled" unless status.fetch("NoNewPrivs") == "1"
%w[CapInh CapPrm CapEff CapBnd CapAmb].each do |field|
  abort "Container retains capabilities: #{field}" unless Integer(status.fetch(field), 16).zero?
end
puts "Runtime security verified: UID 10001, no new privileges, no Linux capabilities"
