# What sdk/component.mk has to know about slopinstall.

# The version of the next release, only here: slopinstall does not print one.
RELEASE_VERSION   := 0.3.0
RELEASE_PROGRAMS  := slopinstall
RELEASE_SCRIPTS   := slopinstall
RELEASE_DIRECTORY := libexec
RELEASE_SOURCES   := LICENSE slopinstall/slopinstall.sl

# Every step in its order and its failure, with replaced tools: the test has no disk.
$(eval $(call BOOT_TEST,slopinstall,tests/slopinstall/boot.sl,slopinstall))

# Ctrl-C on a real console, typed by a program on the build computer.
QEMU_SUITES += run-test-console
.PHONY: run-test-console
run-test-console: $(BUILD)/.audit-slopinstall
	@BUILD="$(BUILD)" KERNEL="$(KERNEL)" PYTHON="$(PYTHON)" TIMEOUT="$(TIMEOUT)" \
	    $(PYTHON) scripts/tests/console-test.py $(SLOPINSTALL)
