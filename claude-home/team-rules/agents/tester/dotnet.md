# Tester stack file: .NET

`tester` reads this file when the test target has a `.csproj` file.

## Discovery checklist

- Detect the framework — xUnit, NUnit, or MSTest — **and its major version**. The APIs and the test
  lifecycle differ across major versions.
- Search for the existing test helpers, base classes, fixtures, builders, and test-data conventions
  before you create one. Reuse them.
- Find out whether the integration tests use a different database provider or a different host
  factory than production. A test that passes on the in-memory provider can fail on the real one.
- Detect the mock library in use, such as Moq or NSubstitute. Do not add a second one.

## Test output

- Build once after each change to a test file or a production file, with
  `dotnet build -v:minimal -nologo -clp:NoSummary`. Then run
  `dotnet test --no-build -v q --nologo --filter <FullyQualifiedName~...> --logger "console;verbosity=minimal"`.
