# I²C Controller | RTL Design & ASIC Case Study

[![RTL regression](https://github.com/yagneswarg2005-ux/I2C-DESIGN/actions/workflows/rtl-regression.yml/badge.svg?branch=main)](https://github.com/yagneswarg2005-ux/I2C-DESIGN/actions/workflows/rtl-regression.yml)
![Language](https://img.shields.io/badge/RTL-Verilog-0A65C9)
![Verification](https://img.shields.io/badge/Testbench-SystemVerilog-6B46C1)
![Physical design](https://img.shields.io/badge/ASIC-SAED32-176B55)
![Flow](https://img.shields.io/badge/EDA-Synopsys-973F98)

**A digital hardware project combining an I²C protocol controller, protocol-level verification, and a 32 nm ASIC design case study.** Built to demonstrate FSM design, serial communication, RTL verification, and physical-design interpretation.

[Controller RTL](rtl/i2c_master.v) · [Self-checking testbench](simulations/testbenches/tb_i2c_master.sv) · [Integration guide](docs/controller_v2.md) · [Original project report](docs/Miniproject%20template-UG_guddu.pdf)

## Architecture

```mermaid
flowchart LR
    H["Host\naddress, R/W, data, start"] --> FSM["Transaction FSM\nSTART → address → byte → STOP"]
    FSM --> D["SCL timing / stretch wait"]
    FSM <--> R["Shift register + bit counter"]
    D --> SCL["SCL · 0 / Z"]
    R --> SDA["SDA · 0 / Z"]
    SCL --> SYNC["Bus input synchronizers"]
    SDA --> SYNC
    SYNC --> FSM
    FSM --> OUT["busy · done · nack · rx_data"]
```

### What the enhanced RTL implements

| Capability | Implementation |
|---|---|
| Addressing | 7-bit address + R/W bit, MSB first |
| Write / read | One data byte per transaction |
| START / STOP | Separate low/high timing phases |
| ACK / NACK | Address ACK, data ACK, final read NACK |
| Open-drain I/O | Both SCL and SDA drive low or release only |
| Clock stretching | Wait for external SCL to rise |
| Timing | Independently configurable low/high cycle counts |
| Host interface | Captured command, busy, done pulse, sticky NACK |

The enhanced RTL is separate from the original implementation so the original ASIC case study remains traceable.

## Original physical-design case study

Additional reference: [I²C project PDF](docs/i2c.pdf).

The original project documents the use of Synopsys Design Compiler / IC Compiler II with the SAED32 RVT standard-cell library. These numbers are **historical, user-reported project figures**, not measurements of the enhanced controller.

| Metric | Reported value |
|---|---:|
| Technology | SAED 32 nm |
| Total standard cells | 80 |
| Combinational / sequential | 61 / 19 |
| Cell area | 264.06 µm² |
| Estimated total area | 317.46 µm² |
| Example clock-to-SDA output path | 0.33 ns |

The 0.33 ns output-path figure alone does **not** establish core Fmax, timing closure across all corners, or I²C electrical compliance. Raw signoff files are not included; the enhanced RTL has not been re-synthesized in SAED32.

<details>
<summary>Original simulation waveform preview</summary>

![Original I2C simulation waveform](simulations/testbenches/preview.webp)

This is an existing project artifact, not a waveform produced by the enhanced testbench.
</details>

## Run the regression

Install Icarus Verilog and `vvp`, then run from the repository root (Linux/macOS/WSL):

```bash
make test
```

Or use any terminal with Icarus installed:

```bash
mkdir build
iverilog -g2012 -Wall -s tb_i2c_master -o build/i2c_master.vvp rtl/i2c_master.v simulations/testbenches/tb_i2c_master.sv
vvp build/i2c_master.vvp
```

Open the generated waveform in GTKWave:

```bash
gtkwave build/i2c_master.vcd
```

**Verified regression:** all eight self-checking transactions passed in [GitHub Actions](https://github.com/yagneswarg2005-ux/I2C-DESIGN/actions/runs/50623504959) (20 December 2026). The run also uploaded a VCD waveform artifact. The testbench aborts with a nonzero exit status on any mismatch.

| Verification scenario | Checks |
|---|---|
| Successful write | Address, R/W, data, both ACK slots, STOP |
| Address NACK | Abort data phase and report NACK |
| Write data NACK | Report error after the data byte |
| Stretched write | Target can hold SCL low |
| Successful read | Actual returned byte and final controller NACK |
| Read address NACK | No read data phase; clean STOP |
| Stretched read | Read with address ACK clock stretch |
| Write after a previous transaction | Reuse of the controller |

Each transaction also checks the busy/done contract, captured inputs, ignored busy-time requests, and idle bus. Expected final message: `RESULT: PASS (8 transactions)`. This is a functional RTL regression, not protocol electrical or ASIC signoff.

## Integration at a glance

```verilog
i2c_master #(.LOW_CYCLES(250), .HIGH_CYCLES(250)) u_i2c (
    .clk(clk), .rst_n(rst_n),
    .start(start), .addr(slave_addr), .read(read_enable),
    .tx_data(tx_byte), .rx_data(rx_byte),
    .busy(busy), .done(done), .nack(nack),
    .scl(scl), .sda(sda)
);
```

For a 50 MHz host clock the example targets approximately 100 kHz or slightly slower on an ideal bus due to FSM and synchronization overhead. Real boards need appropriate external pull-up resistors and I/O voltage compatibility. See the [integration guide](docs/controller_v2.md) for timing and interface details.

## Repository map

| Path | Purpose |
|---|---|
| [rtl/i2c_master.v](rtl/i2c_master.v) | Enhanced synthesizable controller |
| [simulations/testbenches/tb_i2c_master.sv](simulations/testbenches/tb_i2c_master.sv) | Portable self-checking regression |
| [Makefile](Makefile) | Reproducible simulation command |
| [docs/controller_v2.md](docs/controller_v2.md) | Interface contract, architecture and limitations |
| [schematics/i2c.v](schematics/i2c.v) | Original RTL (preserved) |
| [simulations/testbenches/i2c_tb.v](simulations/testbenches/i2c_tb.v) | Original simulator-specific testbench |
| [docs/Miniproject template-UG_guddu.pdf](docs/Miniproject%20template-UG_guddu.pdf) | Original academic project report |
| [reports/timing_analysis_report.md](reports/timing_analysis_report.md) | Original historical timing narrative |
| [CHANGELOG.md](CHANGELOG.md) | Project history |

## Engineering scope

This is a single-controller, single-byte I²C implementation. It does not implement multi-controller arbitration, target (slave) mode, 10-bit addressing, repeated START, burst transfers, bus recovery or clock-stretch timeouts. Electrical and physical-design signoff are outside the enhanced RTL verification scope.

Next steps: multi-byte register accesses, repeated START, formal protocol properties, then re-synthesis and timing/area comparison with the original design.

## Author

**Yagneswar** · VLSI / RTL design

Reference: [NXP I²C bus specification (UM10204)](https://www.nxp.com/docs/en/user-manual/UM10204.pdf).

Feedback and reproducible bug reports are welcome through [GitHub Issues](../../issues).
