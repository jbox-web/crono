# frozen_string_literal: true

module Crono
  # Cronotab loads the scheduling DSL file (config/cronotab.rb), whose top-level
  # code registers jobs on Crono.scheduler.
  class Cronotab
    # Uses `load` (not `require`) on purpose: the cronotab must stay re-evaluable
    # so a fresh scheduler can be populated more than once in a single process
    # (e.g. across rake tasks and between examples in the test suite).
    def self.process(cronotab_path = nil)
      cronotab_path ||= ENV['CRONOTAB'] || (defined?(Rails) &&
                        File.join(Rails.root, Config::CRONOTAB))
      raise 'No cronotab defined' unless cronotab_path

      load cronotab_path
    end
  end
end
