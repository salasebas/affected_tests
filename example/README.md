# Select the tests that a change affects

This example package has two tests. `lib/checkout.dart` imports `lib/cart.dart`.

```text
lib/cart.dart
lib/checkout.dart
lib/profile.dart
test/checkout_test.dart   # imports lib/checkout.dart
test/profile_test.dart    # imports lib/profile.dart
```

Edit `lib/cart.dart`, then print the plan.

```sh
affected_tests select --base origin/main
```

The CLI prints the plan on one line. This copy is formatted and leaves out the
commit hashes in `base` and `head`.

```json
{
  "mode": "selected",
  "reason": "Tests transitively depend on the changed Dart sources.",
  "changed_files": ["lib/cart.dart"],
  "ignored_files": [],
  "tests": ["test/checkout_test.dart"],
  "total_tests": 2
}
```

Run the selected test. The CLI adds its path to the command after `--`.

```sh
affected_tests run --base origin/main -- dart test
```
