---
title: Testing
parent: Getting started
lang: en
permalink: /getting-started/testing/
nav_order: 7
---

# Testing

In this chapter you run the project's tests with `boto test`, read the command's options and write a test that calls the endpoint directly, with `call`, without a server and without the Rack stack. It is the fastest way to test an endpoint's logic.

## Step 1: see the command options

```bash
bin/boto help test
```

```text
Usage: boto test [project] [--affected] [--base REF]

Run the tests of the solution's projects

Options:
  --affected   Only projects affected by changes since the base ref
  --base REF   Git ref to compare with (default main)
```

Without an argument, `boto test` runs the tests of all the projects. With a name, it runs only that project's tests. With `--affected`, it runs only the projects changed since `--base` (the default is `main`).

## Step 2: run the current tests

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 22051

# Running:

............................

Finished in 0.007064s, 3963.7599 runs/s, 5662.5142 assertions/s.

28 runs, 40 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

The 28 tests are the ones you wrote in the earlier chapters, and they all pass. `--seed` changes the order in which the tests run, and it is different on each run.

## Step 3: test the endpoint by calling `call`

The endpoint tests in chapter 5 use `Rack::MockRequest`, which goes through the whole plugin stack. To test only the logic, call `call` directly, with the params as keyword args. The file `apps/sales/test/endpoints/products/show_call_test.rb` does this for `show`:

```ruby
# frozen_string_literal: true

require "test_helper"

class Sales::Products::ShowCallTest < Minitest::Test
  def test_call_returns_the_product
    Sales::ProductRepository.transaction(rollback: :always) do
      product = Sales::ProductRepository.create(name: "Caneca", price: BigDecimal("19.90"))

      assert_equal "Caneca", Sales::Products::Show.new.call(id: product.id).name
    end
  end

  def test_call_raises_not_found_for_a_missing_product
    assert_raises(Boto::Error::NotFound) { Sales::Products::Show.new.call(id: 999_999) }
  end
end
```
{: data-file="apps/sales/test/endpoints/products/show_call_test.rb" }

The first test checks the return value. The second checks that a missing id raises `Boto::Error::NotFound`: Boto turns that exception into a 404, at the HTTP boundary. The `call` test does not need to go through that boundary to prove the rule.

Use `call` for an endpoint's logic, and `Rack::MockRequest` when what you want to prove is the HTTP response: status, headers and body. The two kinds of test complement each other.
{: .note }

## Step 4: run the tests again

```bash
bin/boto test sales
```

```text
== sales
Run options: --seed 42699

# Running:

..............................

Finished in 0.013789s, 2175.6473 runs/s, 3045.9062 assertions/s.

30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
1 project tested, 0 failed
```

The two new tests were added: there are 30 runs now.

## Step 5: run all the projects, with and without YJIT

```bash
bin/boto test
```

```text
== catalog
Run options: --seed 63757

# Running:

.....

5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
Run options: --seed 42428

# Running:

..............................

Finished in 0.013440s, 2232.1429 runs/s, 3125.0000 assertions/s.

30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
RUBY_YJIT_ENABLE=1 bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

```bash
env -u RUBY_YJIT_ENABLE bin/boto test
```

```text
== catalog
...
5 runs, 5 assertions, 0 failures, 0 errors, 0 skips
== sales
...
30 runs, 42 assertions, 0 failures, 0 errors, 0 skips
2 projects tested, 0 failed
```

The suite passes in both modes. It is worth running both before you push a change.

**What happened.** Each project has a `test/` folder that mirrors the code, and `boto test` runs all of them. A test can call the endpoint directly (with `call`) or go through the Rack stack (with `Rack::MockRequest`). See [Testing]({{ '/guide/testing/' | relative_url }}).
{: .note }

**Next chapter:** [Securing the API]({{ '/getting-started/securing-the-api/' | relative_url }}).
