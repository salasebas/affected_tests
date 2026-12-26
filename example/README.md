# Select the tests that a change affects

This example package has two tests. `lib/checkout.dart` imports `lib/cart.dart`.

```text
lib/cart.dart
lib/checkout.dart
lib/profile.dart
test/checkout_test.dart   # imports lib/checkout.dart
test/profile_test.dart    # imports lib/profile.dart
```

Edit `lib/cart.dart`, then print the plan. `--explain` shows the import chain.

```sh
affected_tests select --base origin/main --explain
```

The CLI prints the plan on one line. This copy is formatted and leaves out the
commit hashes in `base` and `head`. `packages` has one entry, or one for each
package in the repository with `--workspace`. Its `root` starts at the
repository, and its `tests` start at that root.

```json
{
  "mode": "selected",
  "reason": "Tests that import the changed files.",
  "changed_files": ["lib/cart.dart"],
  "packages": [
    {
      "name": "shop",
      "root": ".",
      "tests": ["test/checkout_test.dart"],
      "total_tests": 2,
      "explanations": {
        "test/checkout_test.dart": [
          "test/checkout_test.dart",
          "lib/checkout.dart",
          "lib/cart.dart"
        ]
      }
    }
  ]
}
```

Run the selected test. The CLI adds its path to the command after `--`.

```sh
affected_tests run --base origin/main -- dart test
```
