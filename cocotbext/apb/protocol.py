"""APB protocol checker for bridge stress tests (PeakRDL-safe SETUP timing)."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from cocotb import start_soon
from cocotb.triggers import RisingEdge

from .apb_bus import ApbBus


@dataclass
class ApbPhaseStats:
    txns: int = 0
    setup_violations: int = 0


class ApbPhaseChecker:
    """Assert exactly one SETUP (psel && !penable) before each completed ACCESS."""

    def __init__(
        self,
        bus: ApbBus,
        clock: Any,
        stats: ApbPhaseStats | None = None,
    ) -> None:
        self.bus = bus
        self.clock = clock
        self.stats = stats if stats is not None else ApbPhaseStats()
        self._coro = None

    def start(self) -> None:
        if self._coro is not None:
            self._coro.kill()
        self._coro = start_soon(self._run())

    def stop(self) -> None:
        if self._coro is not None:
            self._coro.kill()
            self._coro = None

    @staticmethod
    def _sig_int(sig, default: int = 0) -> int:
        if not sig.value.is_resolvable:
            return default
        return int(sig.value)

    async def _run(self) -> None:
        saw_setup = False
        in_access = False
        while True:
            await RisingEdge(self.clock)
            psel = self._sig_int(self.bus.psel)
            penable = (
                self._sig_int(self.bus.penable) if hasattr(self.bus, "penable") else 0
            )
            pready = self._sig_int(self.bus.pready)

            if psel and not penable:
                if saw_setup or in_access:
                    self.stats.setup_violations += 1
                    raise AssertionError(
                        "APB protocol: extra SETUP cycle (PeakRDL would double-capture)"
                    )
                saw_setup = True
            elif psel and penable:
                if not saw_setup:
                    self.stats.setup_violations += 1
                    raise AssertionError("APB protocol: ACCESS without SETUP")
                in_access = True
                if pready:
                    self.stats.txns += 1
                    saw_setup = False
                    in_access = False
            else:
                if saw_setup and not in_access:
                    self.stats.setup_violations += 1
                    raise AssertionError("APB protocol: SETUP aborted without ACCESS")
                saw_setup = False
                in_access = False
