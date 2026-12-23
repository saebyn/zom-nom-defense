# GUT (Godot Unit Testing) Framework

This project uses [GUT (Godot Unit Testing)](https://github.com/bitwes/Gut) v9.6.0 for automated testing.

## Installation

GUT is included as a git submodule to keep the repository size small and allow easy updates.

### First-time Setup

When cloning the repository, initialize the submodules:

```bash
git clone <repository-url>
cd zom-nom-defense
git submodule update --init --recursive
```

Or clone with submodules in one command:

```bash
git clone --recurse-submodules <repository-url>
```

### Addon Structure

The GUT addon is organized as follows:
- `external/Gut` - Git submodule pointing to the official GUT repository
- `external/.gdignore` - Prevents Godot from importing external dependencies
- `addons/gut` - Symlink to `../external/Gut/addons/gut` (committed to git)

This approach keeps the repository clean while maintaining easy access to the addon.

## Overview

GUT is a unit testing framework for Godot that provides:
- Test discovery and execution
- Assertions and expectations
- Test doubles (mocks, stubs, spies)
- Integration with Godot's scene tree
- Command-line test running for CI/CD

## Running Tests

### Command Line

The easiest way to run tests is using the provided script:

```bash
./run_tests.sh
```

On Linux the script isolates Save Slots and settings in a temporary directory
for each run. Running GUT directly or through the editor can delete local Save Slots.

### Focused mutation tests

Use `scripts/mutate.py` to run [gdmutant](https://github.com/kphutt/gdmutant)
on Linux. The wrapper runs GUT in a temporary copy of the current project and
its imported assets, with a private `user://` for Save Slots and settings.
Running gdmutant directly can edit the checkout and use real Save Slots.

From the project root, install the pinned tool with Python 3.12+:

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r scripts/requirements-mutation.txt
```

Preview automatically generated mutations without starting Godot:

```bash
.venv/bin/python scripts/mutate.py Stages/Scenarios/scenario.gd --dry-run
```

For a real run, import the game first and put `godot` on `PATH`. Start with
one shard (a fraction of the mutations), since each mutation runs tests again:

```bash
mkdir -p artifacts
.venv/bin/python scripts/mutate.py Stages/Scenarios/scenario.gd \
  --test tests/integration/test_scenario_completion_flow.gd \
  --shard 1/50 --html artifacts/scenario.html --json artifacts/scenario.json
```

Pass project-relative `.gd` files and repeat `--test` for additional GUT suites.
Remove `--shard` to run the full selection. Use `--since HEAD` for local edits
or `--since origin/main` for changed lines on a branch. `--coverage-analysis
per-file` can narrow each mutation to relevant suites. `--jobs 2` runs two
workers, each with an additional project copy.

Review **survived** changes for gaps or equivalent behavior. gdmutant counts
timeouts toward the mutation score; inspect them separately before assuming a
test caught the change. A completed run exits 0 even with surviving mutations.
Exit 1 indicates baseline or coverage verification failure; 2 indicates a setup
or input error. Run the wrapper tests with `.venv/bin/python tests/tools/test_mutate.py`.

### From Godot Editor

1. Open the project in Godot Editor
2. Go to the bottom panel and select the "Gut" tab
3. Click "Run All" to execute all tests
4. View results in the GUT panel

### CI/CD Integration

For CI/CD pipelines, run tests headlessly:

```bash
./godot --headless -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json
```

Exit code 0 indicates all tests passed; non-zero indicates failures.

## Test Structure

Tests are organized into two main directories:

```
tests/
├── unit/               # Unit tests for individual components
│   ├── test_currency_manager.gd
│   └── test_logger.gd
└── integration/        # Integration tests for system interactions
    └── test_system_integration.gd
```

### Unit Tests

Unit tests focus on testing individual components in isolation. They should:
- Test a single class or function
- Use test doubles for dependencies
- Be fast and independent
- Follow the Arrange-Act-Assert pattern

### Integration Tests

Integration tests verify that multiple components work correctly together. They should:
- Test interactions between systems
- Verify data flows correctly through the application
- Test autoload interactions
- Be independent of each other

## Writing Tests

All test files must:
1. Extend `GutTest`
2. Have names starting with `test_` (configurable in `.gutconfig.json`)
3. End with `.gd` extension
4. Contain functions starting with `test_` for test cases

### Example Test

```gdscript
extends GutTest

func before_each():
  # Setup code run before each test
  pass

func after_each():
  # Cleanup code run after each test
  pass

func test_example():
  # Arrange
  var expected = 42
  
  # Act
  var actual = some_function()
  
  # Assert
  assert_eq(actual, expected, "Should return 42")
```

## Common Assertions

- `assert_eq(got, expected, message)` - Values are equal
- `assert_ne(got, expected, message)` - Values are not equal
- `assert_true(got, message)` - Value is true
- `assert_false(got, message)` - Value is false
- `assert_null(got, message)` - Value is null
- `assert_not_null(got, message)` - Value is not null
- `assert_has(container, item, message)` - Container has item
- `assert_does_not_have(container, item, message)` - Container doesn't have item

See [GUT documentation](https://github.com/bitwes/Gut/wiki/Asserts-and-Methods) for complete assertion list.

## Configuration

Test configuration is in `.gutconfig.json`:

```json
{
  "dirs": ["res://tests/unit", "res://tests/integration"],
  "include_subdirs": true,
  "prefix": "test_",
  "suffix": ".gd"
}
```

## Test Doubles

GUT supports creating test doubles (mocks, spies, stubs):

```gdscript
# Create a double
var double = double(MyClass)

# Stub a method
stub(double, 'my_method').to_return(42)

# Spy on method calls
var spy = spy(MyClass)
spy.my_method()
assert_called(spy, 'my_method')
```

## Best Practices

1. **Test Isolation**: Each test should be independent and not rely on other tests
2. **Setup/Teardown**: Use `before_each()` and `after_each()` for setup and cleanup
3. **Clear Names**: Use descriptive test names that explain what is being tested
4. **One Assertion Per Concept**: Test one thing at a time
5. **Arrange-Act-Assert**: Follow the AAA pattern for clarity
6. **Fast Tests**: Keep tests fast by avoiding unnecessary delays
7. **No External Dependencies**: Tests should not depend on network, filesystem (except user://), etc.

## Resources

- [GUT GitHub Repository](https://github.com/bitwes/Gut)
- [GUT Documentation](https://github.com/bitwes/Gut/wiki)
- [GUT API Reference](https://github.com/bitwes/Gut/wiki/Asserts-and-Methods)

## Troubleshooting

### Tests Not Running

- Ensure GUT plugin is enabled in Project Settings → Plugins
- Check that test files follow naming convention (`test_*.gd`)
- Verify `.gutconfig.json` paths are correct

### Import Errors

- Run asset import: `./godot --headless --import --path .`
- Restart Godot editor after adding new test files

### Autoload Issues

- Tests have access to autoloaded singletons (MyLogger, CurrencyManager, etc.)
- Reset autoload state in `before_each()` to ensure test isolation
