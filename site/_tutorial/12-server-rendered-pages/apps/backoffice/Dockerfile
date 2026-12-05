# syntax=docker/dockerfile:1
# Built from the solution root: docker build -f apps/backoffice/Dockerfile -t backoffice .
ARG RUBY_VERSION=4.0.10
ARG PROJECT=backoffice

FROM ruby:${RUBY_VERSION}-slim AS build
ARG PROJECT
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libssl-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
# Credentials of private gem servers, if any: docker build --secret id=bundle_config,src=$HOME/.bundle/config
RUN --mount=type=secret,id=bundle_config,target=/root/.bundle/config \
    bundle install && bundle exec boto deploy prepare ${PROJECT} --out /app

FROM ruby:${RUBY_VERSION}-slim
RUN useradd --create-home --uid 1000 boto
WORKDIR /app
COPY --from=build --chown=boto:boto /app /app
USER boto
# The ruby image points BUNDLE_APP_CONFIG at /usr/local/bundle; the gems of /app are set up in /app/.bundle.
ENV BOTO_ENV=production BUNDLE_APP_CONFIG=/app/.bundle
EXPOSE 3000
CMD ["bundle", "exec", "boto", "deploy"]
