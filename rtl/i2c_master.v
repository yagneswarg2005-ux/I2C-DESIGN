`timescale 1ns/1ps
// Single-controller I2C byte transactions. External pull-ups required.
// All sequential logic runs on clk; only 0 or Z is driven onto the bus.
module i2c_master #(
    parameter integer LOW_CYCLES = 250,
    parameter integer HIGH_CYCLES = 250
)(
    input wire clk,
    input wire rst_n,
    input wire start,
    input wire [6:0] addr,
    input wire read,
    input wire [7:0] tx_data,
    output reg [7:0] rx_data,
    output reg busy,
    output reg done,
    output reg nack,
    inout wire scl,
    inout wire sda
);
    localparam IDLE=0, START_HOLD=1, BIT_SETUP=2, BIT_LOW=3,
               BIT_RISE=4, BIT_HIGH=5, STOP_SETUP=6, STOP_LOW=7,
               STOP_RISE=8, STOP_HIGH=9, BUS_FREE=10;
    localparam ADDRESS=0, WRITE_BYTE=1, READ_BYTE=2,
               ADDRESS_ACK=3, WRITE_ACK=4, READ_NACK=5;

    reg [3:0] state;
    reg [2:0] phase, bit_index;
    reg [7:0] shifter, saved_tx;
    reg saved_read;
    localparam integer MAX_CYCLES = (LOW_CYCLES > HIGH_CYCLES) ?
                                     LOW_CYCLES : HIGH_CYCLES;
    localparam integer COUNT_W = (MAX_CYCLES > 1) ? $clog2(MAX_CYCLES) : 1;
    reg [COUNT_W-1:0] count;
    reg scl_low, sda_low;
    // Synchronize external lines before using their values in the FSM.
    reg scl_meta, scl_sync, sda_meta, sda_sync;
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scl_meta <= 1'b1; scl_sync <= 1'b1;
            sda_meta <= 1'b1; sda_sync <= 1'b1;
        end else begin
            scl_meta <= scl; scl_sync <= scl_meta;
            sda_meta <= sda; sda_sync <= sda_meta;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            phase <= ADDRESS;
            bit_index <= 3'd7;
            shifter <= 0; saved_tx <= 0; saved_read <= 0;
            count <= 0; scl_low <= 0; sda_low <= 0;
            busy <= 0; done <= 0; nack <= 0; rx_data <= 0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: begin
                    if (start && scl_sync && sda_sync) begin
                        busy <= 1'b1;
                        nack <= 1'b0;
                        saved_tx <= tx_data;
                        saved_read <= read;
                        shifter <= {addr, read};
                        phase <= ADDRESS;
                        bit_index <= 3'd7;
                        sda_low <= 1'b1; // START: SDA falls while SCL is high
                        count <= 0;
                        state <= START_HOLD;
                    end
                end
                START_HOLD: begin
                    if (count == HIGH_CYCLES-1) begin
                        count <= 0;
                        scl_low <= 1'b1;
                        state <= BIT_SETUP;
                    end else count <= count + 1'b1;
                end
                // Change SDA only after SCL has been pulled low.
                BIT_SETUP: begin
                    if (phase == ADDRESS || phase == WRITE_BYTE)
                        sda_low <= ~shifter[bit_index];
                    else
                        sda_low <= 1'b0; // receive, sample ACK, or send final NACK
                    count <= 0;
                    state <= BIT_LOW;
                end
                BIT_LOW: begin
                    if (count == LOW_CYCLES-1) begin
                        scl_low <= 1'b0;
                        count <= 0;
                        state <= BIT_RISE;
                    end else count <= count + 1'b1;
                end
                // A target may hold SCL low after the controller releases it.
                BIT_RISE: if (scl_sync) begin
                    count <= 0;
                    state <= BIT_HIGH;
                end
                BIT_HIGH: begin
                    if (!scl_sync) begin
                        count <= 0;
                        state <= BIT_RISE;
                    end else if (count == HIGH_CYCLES-1) begin
                        scl_low <= 1'b1;
                        count <= 0;
                        state <= BIT_SETUP;
                        case (phase)
                            ADDRESS, WRITE_BYTE: begin
                                if (bit_index == 0)
                                    phase <= (phase == ADDRESS) ? ADDRESS_ACK : WRITE_ACK;
                                else bit_index <= bit_index - 1'b1;
                            end
                            ADDRESS_ACK: begin
                                if (sda_sync != 1'b0) begin
                                    nack <= 1'b1;
                                    state <= STOP_SETUP;
                                end else begin
                                    phase <= saved_read ? READ_BYTE : WRITE_BYTE;
                                    bit_index <= 3'd7;
                                    shifter <= saved_tx;
                                end
                            end
                            WRITE_ACK: begin
                                if (sda_sync != 1'b0) nack <= 1'b1;
                                state <= STOP_SETUP;
                            end
                            READ_BYTE: begin
                                rx_data[bit_index] <= sda_sync;
                                if (bit_index == 0) phase <= READ_NACK;
                                else bit_index <= bit_index - 1'b1;
                            end
                            READ_NACK: state <= STOP_SETUP;
                            default: state <= STOP_SETUP;
                        endcase
                    end else count <= count + 1'b1;
                end
                STOP_SETUP: begin
                    sda_low <= 1'b1;
                    count <= 0;
                    state <= STOP_LOW;
                end
                STOP_LOW: begin
                    if (count == LOW_CYCLES-1) begin
                        scl_low <= 1'b0;
                        count <= 0;
                        state <= STOP_RISE;
                    end else count <= count + 1'b1;
                end
                STOP_RISE: if (scl_sync) begin
                    count <= 0;
                    state <= STOP_HIGH;
                end
                STOP_HIGH: begin
                    if (!scl_sync) begin
                        count <= 0;
                        state <= STOP_RISE;
                    end else if (count == HIGH_CYCLES-1) begin
                        sda_low <= 1'b0; // STOP: SDA rises while SCL is high
                        count <= 0;
                        state <= BUS_FREE;
                    end else count <= count + 1'b1;
                end
                BUS_FREE: begin
                    if (count == LOW_CYCLES-1) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        count <= 0;
                        state <= IDLE;
                    end else count <= count + 1'b1;
                end
                default: begin
                    scl_low <= 0; sda_low <= 0; busy <= 0;
                    state <= IDLE;
                end
            endcase
        end
    end
endmodule
