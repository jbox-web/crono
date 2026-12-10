# Crono - Job scheduler for Rails

[![GitHub license](https://img.shields.io/github/license/jbox-web/crono.svg)](https://github.com/jbox-web/crono/blob/master/LICENSE)
[![GitHub release](https://img.shields.io/github/release/jbox-web/crono.svg)](https://github.com/jbox-web/crono/releases/latest)
[![CI](https://github.com/jbox-web/crono/workflows/CI/badge.svg)](https://github.com/jbox-web/crono/actions)
[![Code Climate](https://codeclimate.com/github/jbox-web/crono/badges/gpa.svg)](https://codeclimate.com/github/jbox-web/crono)
[![Test Coverage](https://codeclimate.com/github/jbox-web/crono/badges/coverage.svg)](https://codeclimate.com/github/jbox-web/crono/coverage)

Crono is a time-based background job scheduler daemon (just like Cron) for Ruby on Rails.


## The Purpose

Currently, there is no such thing as Ruby Cron for Rails.

Well, there's [Whenever](https://github.com/javan/whenever) but it works on top of Unix Cron, so you can't manage it from Ruby.

Crono is pure Ruby. It doesn't use Unix Cron and other platform-dependent things. So you can use it on all platforms supported by Ruby.
It persists job states to your database using Active Record. You have full control of jobs performing process.
It's Ruby, so you can understand and modify it to fit your needs.

![Web UI](https://github.com/jbox-web/crono/raw/master/examples/crono_web_ui.png)


## Requirements

Requires MRI Ruby >= 3.2 and Rails >= 7.0.
Continuously tested against Ruby 3.2/3.3/3.4/4.0/head and Rails 7.2, 8.0 and 8.1.
Other versions are untested but might work fine.


## Installation

Add the following line to your application's Gemfile:

```ruby
gem 'crono'
```

Run the `bundle` command to install it.
After you install Crono, you can run the generator:

```sh
bin/rails generate crono:install
```

It will create a configuration file `config/cronotab.rb` and migration
Run the migration:

```sh
bin/rails db:migrate
```

Now you are ready to move forward to create a job and schedule it.


## Usage

#### Create Job

Crono can use Active Job jobs from `app/jobs/`. The only requirement is that the `perform` method should take no arguments.

Here's an example of a job:

```ruby
# app/jobs/test_job.rb
class TestJob < ActiveJob::Base
  def perform
    # put you scheduled code here
    # Comments.deleted.clean_up...
  end
end
```

The ActiveJob jobs are convenient because you can use one job in both periodic and enqueued ways. But Active Job is not required. Any class can be used as a crono job if it implements a method `perform`:

```ruby
class TestJob # This is not an Active Job job, but pretty legal Crono job.
  def perform(*args)
    # put you scheduled code here
    # Comments.deleted.clean_up...
  end
end
```

Here's an example of a Rake Task within a job:

```ruby
# config/cronotab.rb
require 'rake'

Rails.app_class.load_tasks

class Test
  def perform
    Rake::Task['crono:hello'].invoke
  end
end

Crono.perform(Test).every 5.seconds
```

With the rake task of:

```ruby
# lib/tasks/test.rake
namespace :crono do
  desc 'Update all tables'
  task :hello => :environment do
    puts "hello"
  end
end
```

_Please note that crono uses threads, so your code should be thread-safe_

#### Job Schedule

Schedule list is defined in the file `config/cronotab.rb`, that created using `crono:install`. The semantic is pretty straightforward:

```ruby
# config/cronotab.rb
Crono.perform(TestJob).every 2.days, at: { hour: 15, min: 30 }
Crono.perform(TestJob).every 1.week, on: :monday, at: "15:30"
```

You can schedule one job a few times if you want the job to be performed a few times a day or a week:

```ruby
Crono.perform(TestJob).every 1.week, on: :monday
Crono.perform(TestJob).every 1.week, on: :thursday
```

The `at` can be a Hash:

```ruby
Crono.perform(TestJob).every 1.day, at: { hour: 12, min: 15 }
```

By default a period without `at` is a relative offset from the previous run: a job
declared `every 5.minutes` and started at 18:01:37 runs at 18:06:37, 18:11:37, and so
on. Pass `aligned: true` to snap it onto clock boundaries instead, the way Unix cron
does:

```ruby
Crono.perform(TestJob).every 5.minutes, aligned: true   # :00, :05, :10, ...
Crono.perform(TestJob).every 2.hours, aligned: true     # 00:00, 02:00, 04:00, ...
```

Use it when something outside the daemon expects those exact instants — a Sentry cron
monitor declared as `*/5 * * * *`, for instance, will report failures for check-ins that
arrive at :06:37.

Sub-hourly periods are anchored on the start of the hour and hourly ones on midnight.
DST shifts are whole hours, so anchoring below the hour keeps the grid correct on
transition days.

`aligned` combines with `within`, in which case the job runs on the boundaries that fall
inside the window:

```ruby
Crono.perform(TestJob).every 5.minutes, aligned: true, within: '08:00-20:00'
```

It raises `ArgumentError` when it cannot produce meaningful boundaries: combined with
`at` (which already pins the run to the clock), with a period of 1 day or more (use `at`),
or with a period dividing neither 1 hour nor 1 day, such as `7.minutes` or `5.hours`.

You can schedule a job with arguments, which can contain objects that can be
serialized using JSON.generate

```ruby
Crono.perform(TestJob, 'some', 'args').every 1.day, at: { hour: 12, min: 15 }
```

You can set some options that not passed to the job but affect how the job will be treated by Crono. For example, you can set to truncate job logs (which stored in the database) to a certain number of records:

```ruby
Crono.perform(TestJob).with_options(truncate_log: 100).every 1.week, on: :monday
```

#### Run

To run Crono, first add it to your project as a binstub :

In your Rails project root directory:

```sh
bundle binstubs crono
```

then :

```sh
bin/crono --help
```

crono usage:

```sh
Usage: crono [options]
    -C, --cronotab PATH              Path to cronotab file (Default: config/cronotab.rb)
    -e, --environment ENV            Application environment (Default: development)
    -p, --port PORT                  UDP check port (Default: 9261)
    -v, --verbose                    Print more verbose output
```

#### Run as a daemon

To run Crono as a daemon, please use systemd or supervisor.

* [systemd config sample](https://github.com/jbox-web/crono/blob/master/examples/systemd/crono.service)
* [monit config sample](https://github.com/jbox-web/crono/blob/master/examples/monit/monitrc.conf)

## Web UI

Crono ships a mountable Rails engine that displays the current state of Crono jobs.
Mount it in your `config/routes.rb`:

```ruby
Rails.application.routes.draw do
  mount Crono::Engine, at: '/crono'
  ...
end
```

The engine embeds no authentication: the dashboard exposes every job and its log
(which may contain error backtraces and job output). Protect the mount point
yourself, e.g. behind an authenticated constraint:

```ruby
authenticate :user, ->(u) { u.admin? } do
  mount Crono::Engine, at: '/crono'
end
```


## Capistrano

Use the `capistrano-crono` gem ([github](https://github.com/plashchynski/capistrano-crono/)).


## Support

Feel free to create [issues](https://github.com/jbox-web/crono/issues)


## Known Issues

* Is not compatible with the `protected_attributes` gem. See: [#43](https://github.com/plashchynski/crono/issues/43)


## License

Please see [LICENSE](https://github.com/jbox-web/crono/blob/master/LICENSE) for licensing details.
