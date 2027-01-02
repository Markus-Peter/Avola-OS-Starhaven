#!/usr/bin/bash
# The disk password is asked in the person's language: the kernel argument avola.words=de says which.
check() { return 0; }
depends() { echo systemd plymouth; }
install() {
    inst_multiple cp
    inst_simple "$moddir/avola-words.sh" /usr/libexec/avola-words
    inst_simple "$moddir/avola-words.service" "$systemdsystemunitdir/avola-words.service"
    $SYSTEMCTL -q --root "$initdir" add-wants sysinit.target avola-words.service
}
