# Contributing to en_ID Locale

Thank you for your interest in contributing to the English locale for Indonesia!

## How to Contribute

1. **Fork the Repository**
   - Fork this repository to your GitHub account
   - Clone your fork locally

2. **Create a Branch**
   ```bash
   git checkout -b feature/your-feature-name
   ```

3. **Make Your Changes**
   - Edit the locale file in `localedata/en_ID`
   - Update documentation if needed
   - Add tests for new features

4. **Test Your Changes**
   ```bash
   make test
   ```

5. **Commit Your Changes**
   ```bash
   git commit -m "Brief description of changes"
   ```

6. **Push and Create Pull Request**
   ```bash
   git push origin feature/your-feature-name
   ```

## Guidelines

### Locale File Format

- Use direct UTF-8 text (e.g., `"Monday"` instead of `<U004D><U006F><U006E><U0064><U0061><U0079>`)
- This improves readability and aligns with modern locale best practices
- Follow GNU libc locale format specifications
- Add comments to explain non-obvious choices

### Testing

All changes must pass existing tests and include new tests where applicable:

```bash
# Compile, test the build, then check the scripts
make test

# Test one locale category of the build
./tests/test_en_ID.sh LC_TIME

# Test the locale installed on this system
make test-installed

# Lint the scripts
shellcheck -x ./*.sh tests/*.sh
```

The installers, `ensure-persistence.sh` and `uninstall.sh` change system files, so test them as root in a disposable container, never on your own machine:

```bash
docker run --rm -e EN_ID_TEST_DISPOSABLE=1 -v "$PWD":/src:ro debian:13 bash /src/tests/test_install.sh
```

CI runs the same test on Ubuntu (24.04 and 26.04), Debian, Fedora, Rocky Linux and Arch.

### Documentation

- Update README.md if adding new features
- Document rationale for significant changes
- Keep examples current and accurate

## Code of Conduct

- Be respectful and inclusive
- Focus on constructive feedback
- Help maintain a welcoming environment

## Reporting Issues

Please use the GitHub issue tracker to report:
- Bugs or incorrect behaviour
- Missing features
- Documentation improvements
- Questions about implementation

Include:
- Clear description of the issue
- Steps to reproduce (if applicable)
- Expected vs actual behaviour
- System information (OS, locale version)

## Review Process

1. All contributions require review before merging
2. Changes affecting core functionality need two approvals
3. Documentation-only changes need one approval
4. CI tests must pass

## Questions?

Feel free to open an issue for discussion or contact the maintainers at admin@yatti.id

Thank you for helping improve the en_ID locale!
