# frozen_string_literal: true

# Exercise native libraries and runtime-only packaging in the final image.
require "English"
require "etc"
require "fiddle"
require "find"
require "pg"
require "puma"
require "zlib"

abort "Expected the unprivileged certui user" unless Process.uid == 10_001 && Etc.getpwuid.name == "certui"
abort "libc renameat2 is unavailable" unless Fiddle::Handle::DEFAULT["renameat2"].positive?
abort "PostgreSQL client library is unavailable" unless PG.library_version.positive?
abort "Compression round trip failed" unless Zlib::Inflate.inflate(Zlib::Deflate.deflate("CCI-UI")) == "CCI-UI"

%w[rubocop rubocop-rake brakeman bundler-audit].each do |name|
  abort "Build or audit gem remains: #{name}" unless Gem::Specification.find_all_by_name(name).empty?
end

packages = IO.popen(["dpkg-query", "-W", "-f=${Package} ${db:Status-Status}\n"], &:read)
abort "Cannot inspect runtime packages" unless $CHILD_STATUS.success?
packages.each_line do |line|
  name, status = line.split
  next unless status == "installed"

  abort "Unused login or mount package remains: #{name}" if %w[mount login].include?(name)
  if name.end_with?("-dev") || name.match?(/\A(?:build-essential|binutils.*|gcc(?:-\d+)?|g\+\+(?:-\d+)?|make)\z/)
    abort "Build package remains: #{name}"
  end
end
Find.find("/usr") do |path|
  stat = File.lstat(path)
  abort "SUID/SGID file remains: #{path}" if stat.file? && stat.mode.anybits?(0o6000)
end
puts "Runtime packaging, unprivileged user and native libraries verified"
