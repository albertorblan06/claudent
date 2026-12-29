# Contributing

Bug reports and small, focused pull requests are welcome.

## Development

```bash
bash tests/run.sh                                # safe: fake root, no sudo
shellcheck claudent install.sh tests/*.sh
```

`tests/e2e.sh` changes the system and runs only in CI.

Do not run `claudent lock` from inside a Claude Code session: it locks that session too.

## Guidelines

- Keep it one Bash script that works with Bash 3.2 (the macOS default).
- Root must never execute a file that a normal user can modify.
- Add a test for new behaviour.
- Use [Conventional Commits](https://www.conventionalcommits.org/).
