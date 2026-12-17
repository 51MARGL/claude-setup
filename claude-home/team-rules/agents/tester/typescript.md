# Tester stack file: TypeScript and React

`tester` reads this file when the test target has a `package.json` file.

## Discovery checklist

- Detect the runner, such as Jest or Vitest, and how the `scripts` block of `package.json` runs it.
- Detect the component test library and the end-to-end tool, if the repository has one.
- A host application may consume the repository, and then the repository may have no runnable
  end-to-end setup. Do not try to start it.

## Test output

- Run an npm script with `npm test --silent -- ...`. Run `jest --findRelatedTests <files> --silent`.
  Run `vitest related <files> --run --reporter=dot --silent`.
