# Working on Urubu

For Blood code reviews, regression checks or triaging Urubu findings, use
[the Urubu skill](.agents/skills/urubu/SKILL.md).

Urubu is a native Blood application. Use the installed Blood toolchain (initial
target: 0.0.25). Check `blood -V`, `blood guide`, `blood guide std` and
`blood show NAME` rather than guessing language syntax or effect signatures.

* Keep compiler JSON parsing, source analysis, policy and output separate.
  Never parse compiler terminal text or use a shell to interpolate project paths.
* A failed collector, missing required field or partial analysis must not
  masquerade as a clean run. Keep errors off machine-readable stdout.
* Keep ordinary scans read-only with respect to source. Do not run the target
  application or tests. Document compiler store effects.
* Rule IDs are stable. Include positive, negative and boundary tests. Use
  `*_tests.blood` for test code; never add deliberately invalid Blood to the
  main package. Use temporary packages for integration tests.
* Before committing, inspect the staged diff, run `blood check`, `blood test`,
  `blood lint` and build the executable when an entry point is present. Exercise
  changed CLI behavior on real and malformed inputs. Keep commits atomic.
* Record supported behavior in README.md. SPEC.md is the product contract,
  not a claim that every proposed rule is implemented.
