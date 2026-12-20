# Enhanced I²C controller — integration and design notes

The enhanced controller lives in [rtl/i2c_master.v](../rtl/i2c_master.v). The legacy RTL and historical ASIC reports remain in their original paths for provenance; they do not describe or validate this implementation.

## Interface

| Signal | Direction | Meaning |
|---|---|---|
| clk | input | System clock; all sequential logic uses this clock |
| rst_n | input | Asynchronous active-low reset; releases SCL and SDA |
| start | input | One-cycle request while idle and bus high |
| addr[6:0] | input | Target address |
| read | input | 0: write; 1: read |
| tx_data[7:0] | input | Captured write byte |
| rx_data[7:0] | output | Read result, valid after successful read completion |
| busy | output | High from accepted START until bus-free delay finishes |
| done | output | One system-clock pulse on completion |
| nack | output | Sticky target NACK indication, cleared on a newly accepted request or reset |
| scl / sda | bidirectional | Open-drain pins, requiring external pull-ups |

Drive a one-cycle start pulse only when busy is low and the bus is idle; the host should observe busy rise to confirm acceptance. Address, direction and write data are captured at acceptance. Busy-time requests and requests while the synchronized bus is not idle are ignored. A target can stretch the clock indefinitely; there is no timeout. After an address NACK, no data phase is attempted. The controller NACKs the last byte of a successful single-byte read as part of normal termination; this does not set the target-NACK status.

## Transaction sequences

```text
WRITE: START | addr[6:0] 0 | target ACK | data[7:0] | target ACK | STOP
 READ: START | addr[6:0] 1 | target ACK | data[7:0] | host NACK  | STOP
ERROR: START | addr[6:0] x | target NACK                       | STOP
```

Internally, a byte-phase register selects address, write data, read data, address ACK, write ACK or read NACK. The FSM provides separate START hold, bit setup, bit low, SCL-rise wait, bit high, STOP setup/low/rise/high, and bus-free states. The input lines are sampled through two flip-flops to allow external I/O settling before the FSM reacts.

## Timing configuration

Use LOW_CYCLES and HIGH_CYCLES of at least 5. One count is one input clock period; the additional FSM and synchronization cycles mean actual SCL is slower than the simple estimate. The STOP-to-next-START delay uses LOW_CYCLES. The RTL does not measure or guarantee external line rise time.

Approximate ideal bus examples for a 50 MHz system clock:

| Intended mode | LOW_CYCLES | HIGH_CYCLES | Nominal counted low / high |
|---|---:|---:|---|
| Standard mode | 250 | 250 | 5 µs / 5 µs |
| Fast-mode target | 65 | 60 | 1.3 µs / 1.2 µs |

These are starting parameters rather than measured frequencies or a compliance certificate. Check actual waveform timing, external pull-ups, rise/fall time, board I/O, START/STOP setup and hold, and applicable specification before deployment. Synchronous sampling filters neither glitches nor all metastability effects; use target-specific synchronizer constraints and I/O cells in hardware.

## Verification

The testbench models external bus pull-ups with tri1 and a target which only drives each line low or releases it. It samples every transmitted byte on actual SCL rising edges; tests positive/negative ACK, reads, target clock stretching, captured inputs, ignored requests while busy, STOP, and status. A watchdog detects deadlocks. Timing parameters are shortened for logical simulation, so these tests are not electrical timing verification.

To inspect a waveform after running `make test`, open `build/i2c_master.vcd` with GTKWave and add SCL, SDA, busy, done, nack and dut.state.

## Limitations and future work

- No multi-controller arbitration or target mode.
- No repeated START, register-address sequences, multi-byte bursts or 10-bit addresses.
- No stretch timeout, bus-clear recovery, context retry, or glitch filtering.
- Reset during a transfer releases both lines; coordinated bus recovery is the host's responsibility.
- No new synthesis, CDC signoff, STA, area, power, DRC or LVS claim for enhanced RTL.
