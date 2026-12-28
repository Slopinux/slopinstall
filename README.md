# slopinstall

The installer of [Slopinux](https://github.com/Slopinux/slopinux), a script for its shell `slopsh`. On the
installation medium it asks for a confirmation, prepares an empty disk with
[slopdisk](https://github.com/Slopinux/slopdisk), installs the packages of the medium with
[SPAM](https://github.com/Slopinux/spam), checks everything again and switches the computer off.

The whole program is [slopinstall/slopinstall.sl](slopinstall/slopinstall.sl). The package has it in `libexec/`, because
it is no command: it needs the files of its medium. Never start it on a real computer to try it.

- [docs/slopinstall/README.md](docs/slopinstall/README.md): what it needs, does and refuses
- [docs/slopinstall/STATUS.md](docs/slopinstall/STATUS.md): its state and limits
- [docs/slopinstall/TESTING.md](docs/slopinstall/TESTING.md): what is tested here and what only with a whole medium

[CONTRIBUTING.md](CONTRIBUTING.md) says how to build, test and release it.
