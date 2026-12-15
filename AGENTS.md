# Orbix repository instructions

- The user requires all builds, automated tests, simulators and load checks to run in GitHub Actions, not on the current server. Do not install local test/build dependencies or run test suites here.
- Local source editing and inspection are allowed. Preserve active media services and do not test against live downloads.
- Keep README.md, release notes and server/subtitle/README.md aligned with behavior changes. Never describe a queued or cancelled CI test as passed.
