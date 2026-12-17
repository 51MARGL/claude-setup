# Tester stack file: PowerShell

`tester` reads this file when the test target has a `.ps1` or `.psm1` file.

## Discovery checklist

- Find out whether the repository runs Pester, and which major version. Pester 5 syntax differs from
  Pester 4.
- Never run a destructive script to test it. Run it with `-WhatIf`, or mock the destructive command.

## Test output

- Use `Invoke-Pester -Path <file> -Output Normal` (Pester 5). Never use `Detailed`.
