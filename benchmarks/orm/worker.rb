# frozen_string_literal: true

# One child process of run.rb: worker.rb <config.json> <result.json>. Not meant to be called by hand.
require "json"
require_relative "lib/orm_bench"

config = JSON.parse(File.read(ARGV.fetch(0)), symbolize_names: true)
File.write(ARGV.fetch(1), JSON.generate(OrmBench::Child.new(config).run))
