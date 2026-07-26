# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Crono is a pure-Ruby, time-based background job scheduler daemon (a Cron replacement) for Rails. It runs as a
standalone daemon (`bin/crono`), persists job state to the database via Active Record, and ships as a mountable Rails
Engine that also provides the Web UI. No Unix Cron, no platform-specific dependencies. Requires Ruby >= 3.2 and Rails >= 7.0.

## Commands

Always use the project binstubs (`bin/rspec`, `bin/rubocop`, `bin/rake`, `bin/appraisal`).

- Run the whole suite: `bin/rspec`
- Run one file: `bin/rspec spec/crono/period_spec.rb`
- Run one example: `bin/rspec spec/crono/period_spec.rb:42`
- Lint: `bin/rubocop`
- Default rake task (runs specs): `bin/rake`

### Multi-Rails testing (Appraisal)

Supported Rails versions live in `Appraisals` and are materialized into `gemfiles/rails_{7.2,8.0,8.1}.gemfile`.
CI runs the matrix Ruby 3.2–4.0 × Rails 7.2/8.0/8.1.

- Run specs against a specific Rails: `bin/appraisal rails_8.1 rspec`
- Or set the gemfile directly: `BUNDLE_GEMFILE=gemfiles/rails_8.1.gemfile bin/rspec`
- Regenerate gemfiles after editing `Appraisals`: `bin/appraisal generate`

### Test harness specifics

Specs run against the dummy Rails app in `spec/dummy` (SQLite). The schema is loaded from `spec/dummy/db/schema.rb`
in `spec/config_rspec.rb`; `DatabaseCleaner` (truncation) wraps each example, specs run in **random order**, and
`Crono.scheduler` is reset before each example. `Time.zone_default` is forced to UTC.

## Architecture

### Daemon boot flow

`exe/crono` → `Crono::CLI` (a Singleton). `CLI#parse` reads options into `Crono::Config`; `CLI#run` loads the Rails
app (`config/environment.rb` + `eager_load!`), then `Crono::Cronotab.process` **loads** `config/cronotab.rb` (which
registers jobs via the DSL), then `Crono::Launcher#run` starts the work threads. INT/TERM are trapped and funneled
through a self-pipe to trigger a graceful `:shutdown` lifecycle event and `Launcher#stop`.

Note the `<dirty_patch>` in `CLI#run`: it manually `require`s the `app/models/crono/*` Active Record models because
Rails autoloading does not cover them when the daemon boots outside the normal Rails server context.

### Scheduling DSL

`config/cronotab.rb` uses `Crono.perform(Performer, *args).every(period, at:, on:, within:, aligned:).with_options(...).once_per(...)`.
`Crono.perform` returns a `PerformerProxy` that builds a `Crono::Job` (wrapping a `Crono::Period`) and registers it
on `Crono.scheduler`. A performer is any class with a `perform` method (Active Job classes work, but the `perform`
must take no arguments unless args are passed through the DSL). Args are serialized with `JSON.generate`.

### Runtime threads (`Crono::Launcher`)

Three `safe_thread`s: **heartbeat** (updates the process title every 5s), **poller** (asks `Scheduler#next_jobs` for
the soonest-due jobs, sleeps until then, calls `#perform`), and **socket** (a UDP health server on `config.check_port`,
default 9261, replying `pong` to `ping`).

### Job execution & persistence

`Crono::Job#perform` runs the performer in a **new Thread** (crono is threaded — job code must be thread-safe). Each
job maps to one `Crono::CronoJob` Active Record row (`crono_jobs` table, keyed by `job_id`, which is the human-readable
description). Job output is logged to an in-memory `StringIO` then flushed to the DB row (`log`, `last_performed_at`,
`healthy`) under a `Mutex`; `with_options(truncate_log: N)` caps stored log lines.

`once_per(interval)` provides **distributed single-execution**: `Job#perform_before_interval?` uses a row-level
`SELECT ... FOR UPDATE` lock plus `updated_at` comparison so that with multiple crono nodes sharing a database, only
one node runs the job per interval.

### Period math

`Crono::Period` computes the next run time from the frequency plus `at:` (hour/min), `on:` (weekday, requires period
>= 1 week), `within:` (a time-of-day `Interval`, backed by `Crono::TimeOfDay`), and `aligned:` (snaps sub-day periods
onto clock boundaries instead of drifting from the daemon start time; anchored on the hour below 1 hour, on midnight
above, and rejected with `ArgumentError` when combined with `at:` or when the period divides neither 1 hour nor 1 day).
`aligned:` reaches the `within:` path through the optional `advance` argument of `Interval#next_within` — a change to
one of the two branches of `Period#next` that forgets the other is silently ignored rather than raising. These are the
most logic-dense, edge-case-heavy classes — cover changes with `period_spec.rb`, `interval_spec.rb`-style specs, and
`timecop`.

### Rails Engine & Web UI

`Crono::Engine` (`isolate_namespace Crono`) is a mountable engine: the host app adds `mount Crono::Engine, at: '/crono'`
to its routes. The Web UI is plain Rails MVC under `app/` (`JobsController`, ERB views); Materialize CSS is loaded from
a CDN, so the gem ships no assets. The engine embeds no authentication — the host must protect the mount point.

### systemd integration

`CLI#integrate_with_systemd` (active when `NOTIFY_SOCKET` is set) wires `Crono::SdNotify` ready/stopping notifications
into the `:startup`/`:shutdown` lifecycle events (see `Config#on`) and starts a watchdog thread when requested.

## Conventions

- Autoloading is Zeitwerk (`Zeitwerk::Loader.for_gem` in `lib/crono.rb`). The `generators/` dir is ignored and `cli`
  inflects to `CLI` — respect these when adding files, or the loader will fail.
- `spec/dummy` and `gemfiles/` are excluded from RuboCop; the RSpec plugins and cop tweaks are in `.rubocop.yml`.
- `bin/*` binstubs are committed and are the supported entry points; do not invoke gems via `bundle exec`.
