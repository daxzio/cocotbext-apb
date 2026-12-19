"""Protected address regions for ApbDevice / ApbRam stress tests."""

from __future__ import annotations

from typing import Protocol


class _ProtectDevice(Protocol):
    ro_addrs: list
    wo_addrs: list
    privileged_addrs: list
    instruction_addrs: list


def address_in_list(address: int, addresses: list) -> bool:
    """True if *address* (or its word-aligned form) hits a protect entry.

    Matches :class:`ApbDevice` / :class:`AHBDevice` decode: a singleton like
    ``0x7000`` also covers ``0x7001``–``0x7003``.
    """
    word = int(address) & ~0x3
    for addrs in addresses:
        if isinstance(addrs, int):
            if (addrs & ~0x3) == word:
                return True
        elif addrs[0] <= address < addrs[1] or addrs[0] <= word < addrs[1]:
            return True
    return False


def periph_ro_addrs(base: int) -> list:
    """Read-only region: writes raise slverr / hresp ERROR."""
    return [[base + 0x5000, base + 0x6000], base + 0x7000]


def periph_wo_addrs(base: int) -> list:
    """Write-only region: reads raise slverr / hresp ERROR."""
    return [[base + 0x6000, base + 0x7000], base + 0x8000]


def periph_privileged_addrs(base: int) -> list:
    return [[base + 0x4000, base + 0x5000]]


def periph_instruction_addrs(base: int) -> list:
    return [base + 0x9000]


def configure_protect_regions(
    dev: _ProtectDevice,
    base: int,
    *,
    ro: bool = True,
    wo: bool = True,
    privileged: bool = False,
    instruction: bool = False,
) -> None:
    """Apply standard interconnect stress-test protect maps on *dev*."""
    if ro:
        dev.ro_addrs = periph_ro_addrs(base)
    if wo:
        dev.wo_addrs = periph_wo_addrs(base)
    if privileged:
        dev.privileged_addrs = periph_privileged_addrs(base)
    if instruction:
        dev.instruction_addrs = periph_instruction_addrs(base)


def is_legal_peripheral_addr(
    address: int,
    base: int,
    size: int,
    *,
    check_privileged: bool = False,
    check_instruction: bool = False,
    hprot: int = 0,
) -> bool:
    """Return True when *address* is outside all slverr regions on the peripheral."""
    if not (base <= address < base + size):
        return False
    if address_in_list(address, periph_ro_addrs(base)):
        return False
    if address_in_list(address, periph_wo_addrs(base)):
        return False
    if check_privileged and address_in_list(address, periph_privileged_addrs(base)):
        if (hprot & 0x2) == 0:
            return False
    if check_instruction and address_in_list(address, periph_instruction_addrs(base)):
        if (hprot & 0x1) == 0:
            return False
    return True
