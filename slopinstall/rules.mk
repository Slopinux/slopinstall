# Rules of slopinstall, read after every vars.mk. The program is a slopsh script (D-284), so it is
# only copied. sdk/component.mk checks its first line.

.PHONY: slopinstall

ALL_TARGETS += $(SLOPINSTALL_AUDIT)

$(SLOPINSTALL): slopinstall/slopinstall.sl
	@mkdir -p $(dir $@)
	@install -m 0755 $< $@

$(SLOPINSTALL_AUDIT): $(SLOPINSTALL)
	@touch $@

slopinstall: $(SLOPINSTALL_AUDIT)
