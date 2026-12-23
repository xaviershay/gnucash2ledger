require 'rspec/core/rake_task'

RSpec::Core::RakeTask.new(:spec) do |t|
  t.pattern = 'spec/**/*_spec.rb'
end

desc "Build the gem"
task :build do
  exec('gem build gnucash2ledger.gemspec')
end

task :default => :spec
