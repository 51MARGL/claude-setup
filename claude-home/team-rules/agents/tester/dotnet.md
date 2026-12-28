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

- After you change a test or production file, build once only the test project that you run:
  `dotnet build <test project> -v:minimal -nologo -clp:NoSummary`. This also builds the
  projects that it references.
- Build the whole solution only when the prompt says that criterion (b) fired, or when the prompt
  asks for it.
- Build two or more test projects one after another. Never run two builds at the same time, because
  they lock the same output files.
- Then run
  `dotnet test <test project> --no-build -v q --nologo --filter <FullyQualifiedName~...> --logger "console;verbosity=minimal"`.
- Run two or more unit test projects in parallel, in one PowerShell 7 call, after all the builds.
  Add `'--filter', '<filter>'` only to a project that needs a filter:

  ```powershell
  @(
    @('<project 1>', '--filter', '<filter 1>'),
    @('<project 2>')
  ) | ForEach-Object -ThrottleLimit 4 -Parallel {
    $a = $_
    $out = dotnet test @a --no-build -v q --nologo --logger 'console;verbosity=minimal' 2>&1
    $code = $LASTEXITCODE
    $n = $code ? 200 : 15
    (@("== $($a[0]) exit $code") + ($out | Select-Object -Last $n)) -join "`n"
  }
  ```

- Run each of these alone:
  - An integration test project.
  - A project that uses a database, a broker, or a fixed port.
  - A flaky-test run.
- When you do not know, run the project alone.
- Check the exit code and the counts of each project. A filter that matches zero tests exits with 0
  and prints "No test matches the given testcase filter".
- When a project fails in the parallel run, run it alone once. If it then passes, report that it
  cannot run in parallel.

Why: a build of one project is faster than a solution build, and parallel runs end sooner. Tests
that share a database, a port, or a file can fail when they run together.
