`timescale 1ns/1ps
module tb_i2c_master;
    reg clk=0;
    always #10 clk=~clk;
    reg rst_n=0, start=0, read=0;
    reg [6:0] addr=0;
    reg [7:0] tx_data=0;
    wire [7:0] rx_data;
    wire busy, done, nack;
    tri1 scl, sda;
    reg target_scl_low=0, target_sda_low=0;
    assign scl = target_scl_low ? 1'b0 : 1'bz;
    assign sda = target_sda_low ? 1'b0 : 1'bz;

    // Accelerated logical simulation. Hardware values must meet bus timing.
    i2c_master #(.LOW_CYCLES(5), .HIGH_CYCLES(5)) dut (
        .clk(clk), .rst_n(rst_n), .start(start), .addr(addr),
        .read(read), .tx_data(tx_data), .rx_data(rx_data),
        .busy(busy), .done(done), .nack(nack), .scl(scl), .sda(sda)
    );

    integer passed=0;
    task expect_start;
        begin
            @(negedge sda);
            if (scl !== 1'b1) $fatal(1,"START must occur with SCL high");
        end
    endtask

    task get_byte(input [7:0] expected);
        integer i;
        reg [7:0] observed;
        begin
            for (i=7;i>=0;i=i-1) begin
                @(posedge scl); #1;
                observed[i]=sda;
            end
            if (observed !== expected)
                $fatal(1,"Byte expected %h but saw %h", expected, observed);
        end
    endtask

    task target_ack(input bit ack, input bit stretch);
        time low_start;
        begin
            @(negedge scl);
            low_start=$time;
            target_sda_low=ack;
            if (stretch) begin
                target_scl_low=1;
                repeat (16) @(negedge clk);
                if (scl !== 1'b0) $fatal(1,"SCL not open-drain");
                target_scl_low=0;
            end
            @(posedge scl); #1;
            if (stretch && $time-low_start < 280)
                $fatal(1,"Clock stretch not respected");
            if (sda !== (ack ? 1'b0 : 1'b1))
                $fatal(1,"ACK slot incorrect");
            @(negedge scl);
            target_sda_low=0;
        end
    endtask

    // Entered at falling edge after the target's address ACK.
    task send_read_byte(input [7:0] value);
        integer i;
        begin
            for (i=7;i>=0;i=i-1) begin
                target_sda_low=~value[i];
                @(posedge scl); #1;
                if (sda !== value[i]) $fatal(1,"Read SDA contention");
                @(negedge scl);
            end
            target_sda_low=0;
            @(posedge scl); #1;
            if (sda !== 1'b1) $fatal(1,"Controller must NACK final read byte");
            @(negedge scl);
        end
    endtask

    task expect_stop;
        begin
            @(posedge scl); #1;
            if (sda !== 1'b0) $fatal(1,"STOP setup missing");
            @(posedge sda);
            if (scl !== 1'b1) $fatal(1,"STOP must occur with SCL high");
        end
    endtask

    task host_request(input [6:0] a, input bit r, input [7:0] d,
                      input bit expected_nack, input [7:0] expected_rx);
        begin
            @(negedge clk);
            addr=a; read=r; tx_data=d; start=1;
            @(negedge clk);
            start=0;
            if (busy !== 1'b1) $fatal(1,"Controller did not accept request");
            // Modify inputs during the transfer; captured request must survive.
            addr=~a; read=~r; tx_data=~d;
            // A second pulse while busy must be ignored.
            repeat (2) @(negedge clk);
            start=1;
            @(negedge clk); start=0;
            wait(done===1'b1); #1;
            if (busy !== 1'b0 || nack !== expected_nack)
                $fatal(1,"Wrong completion status");
            if (r && !expected_nack && rx_data !== expected_rx)
                $fatal(1,"Read expected %h, got %h", expected_rx, rx_data);
            if (scl !== 1'b1 || sda !== 1'b1) $fatal(1,"Bus not idle");
            @(negedge clk); @(negedge clk);
            if (done !== 1'b0 || nack !== expected_nack)
                $fatal(1,"done must pulse, nack must persist");
        end
    endtask

    task transaction(input [6:0] a, input bit r, input [7:0] d,
                     input bit addr_ack, input bit data_ack, input bit stretch);
        begin
            fork
                host_request(a,r,d,!addr_ack || (!r && !data_ack),d);
                begin
                    expect_start;
                    get_byte({a,r});
                    target_ack(addr_ack,stretch);
                    if (addr_ack) begin
                        if (r) send_read_byte(d);
                        else begin
                            get_byte(d);
                            target_ack(data_ack,0);
                        end
                    end
                    expect_stop;
                end
            join
            passed=passed+1;
            $display("PASS transaction %0d: addr=%h read=%b data=%h addr_ack=%b data_ack=%b stretch=%b",
                     passed,a,r,d,addr_ack,data_ack,stretch);
        end
    endtask

    initial begin
        $dumpfile("build/i2c_master.vcd");
        $dumpvars(0,tb_i2c_master);
        // Force a real active-low reset edge.
        rst_n=1; #1 rst_n=0;
        repeat(4) @(negedge clk);
        rst_n=1;
        repeat(4) @(negedge clk);
        if (busy !== 0 || done !== 0 || nack !== 0 || scl !== 1 || sda !== 1)
            $fatal(1,"Reset failed");

        transaction(7'h5a,0,8'ha5,1,1,0);
        transaction(7'h32,0,8'h00,0,0,0);
        transaction(7'h42,0,8'hff,1,0,0);
        transaction(7'h27,0,8'h3c,1,1,1);
        transaction(7'h15,1,8'h96,1,1,0);
        transaction(7'h62,1,8'h00,0,0,0);
        transaction(7'h11,1,8'hff,1,1,1);
        transaction(7'h33,0,8'h00,1,1,0);
        $display("RESULT: PASS (%0d transactions)",passed);
        $finish;
    end
    initial begin
        #2000000;
        $fatal(1,"Watchdog: incomplete transaction");
    end
endmodule
