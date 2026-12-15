# Runner of the ORM suite, built from the repository root (compose.yaml does it): the same Ruby, with libpq, so
# sequel_pg builds and Sequel runs as it does in production.
FROM ruby:4.0-slim

RUN apt-get update \
  && apt-get install -y --no-install-recommends build-essential libpq-dev libyaml-dev \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /boto
COPY gems/boto-rb gems/boto-rb
COPY gems/boto-rb-data gems/boto-rb-data
COPY benchmarks/orm/Gemfile benchmarks/orm/Gemfile.lock benchmarks/orm/
WORKDIR /boto/benchmarks/orm
ENV BUNDLE_WITH=sequel_pg
RUN bundle install
COPY benchmarks/orm .

ENTRYPOINT ["bundle", "exec", "ruby", "run.rb"]
