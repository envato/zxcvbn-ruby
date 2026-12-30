# frozen_string_literal: true

require File.expand_path('lib/zxcvbn/version', __dir__)

Gem::Specification.new do |gem|
  gem.name        = 'zxcvbn-ruby'
  gem.version     = Zxcvbn::VERSION
  gem.summary     = "Ruby port of Dropbox's zxcvbn.js JavaScript password strength estimator"
  gem.description = "Ruby port of Dropbox's zxcvbn.js JavaScript password strength estimator, " \
                    'providing v4 compatibility.'
  gem.authors     = ['Steve Hodgkiss', 'Matthieu Aussaguel', 'Orien Madgwick']
  gem.email       = ['steve@hodgkiss.me', 'matthieu.aussaguel@gmail.com', '_@orien.io']
  gem.homepage    = "https://github.com/envato/#{gem.name}"
  gem.license     = 'MIT'

  gem.metadata = {
    'allowed_push_host' => 'https://rubygems.org',
    'bug_tracker_uri' => "#{gem.homepage}/issues",
    'changelog_uri' => "#{gem.homepage}/blob/HEAD/CHANGELOG.md",
    'documentation_uri' => "https://www.rubydoc.info/gems/#{gem.name}/#{gem.version}",
    'homepage_uri' => gem.homepage,
    'source_code_uri' => "#{gem.homepage}/tree/v#{gem.version}",
    'rubygems_mfa_required' => 'true'
  }

  gem.required_ruby_version = '>= 3.3'

  gem.require_paths = ['lib']

  gem.files = `git ls-files -z`.split("\x0").reject do |file|
    file.match?(Regexp.new(<<~'PATTERN', Regexp::EXTENDED))
      ^(
        \.
        | CODE_OF_CONDUCT.md
        | Gemfile
        | Rakefile
        | Guardfile
        | zxcvbn-ruby.gemspec
        | rbs_collection.yaml
        | benchmark/
        | spec/
      )
    PATTERN
  end
end
