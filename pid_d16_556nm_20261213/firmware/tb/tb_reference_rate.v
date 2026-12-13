`timescale 1ns/1ps
// AD7606 timing under a fixed 32 cycle (640 ns) BUSY interval.
// Test setpoint cadence separately from the AD9248 feedback clock.
module tb_reference_rate;

    reg read_ch2=0;
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    wire [15:0] db;
    wire [2:0] os;
    wire convst, stby_n, wr_n, reset, rd_n, cs_n, busy, frstdata;
    wire signed [17:0] raw;
    wire valid, ready, fault, frst_ok, cfg_ok;
    wire [7:0] id_reg, range_rb, bw_rb, os_rb;
    reg signed [17:0] source=0;
    reg [1:0] busy_mode=0, frst_pattern=2'b10;
    reg [4:0] corrupt_read=0;
    ad7606c18_drv #(.SIM_FAST(1)) dut (
        .read_ch2(read_ch2), .sys_clk(clk), .sys_rst_n(rst_n), .ad7606_db(db), .ad7606_os(os),
        .ad7606_convst(convst), .ad7606_stby_n(stby_n), .ad7606_wr_n(wr_n),
        .ad7606_reset(reset), .ad7606_rd_n(rd_n), .ad7606_cs_n(cs_n),
        .ad7606_busy(busy), .ad7606_frstdata(frstdata), .ch1_raw18(raw),
        .adc2_valid_pulse(valid), .adc2_ready(ready), .adc2_fault(fault),
        .frstdata_ok(frst_ok), .cfg_ok(cfg_ok), .id_reg(id_reg), .range_rb(range_rb),
        .bw_rb(bw_rb), .os_rb(os_rb)
    );
    ad7606c18_model adc(clk, rst_n, reset, cs_n, wr_n, rd_n, convst, db,
                        source, busy_mode, frst_pattern, corrupt_read, busy, frstdata);

    integer interval;
    time start;
    task measure(input [0:0] dual);
    begin
        read_ch2=dual;
        repeat (6) @(posedge valid);
        @(posedge valid); start=$time;
        repeat (100) @(posedge valid);
        interval=($time-start)/100;
        if(interval !== (dual ? 1200 : 1000))
            $fatal(1,"reference cadence dual=%d interval=%d",dual,interval);
        $display("ANALOG_TIMING read_V2=%0d valid_period_ns=%0d",dual,interval);
    end
    endtask
    initial begin
        repeat(5) @(negedge clk); rst_n=1;
        measure(0);
        measure(1);
        measure(0);
        $display("REVISION_PASS reference_rate BUSY=640ns single=1000ns dual=1200ns stopped=1000ns");
        $finish;
    end
    initial begin #1200000;$fatal(1,"timeout");end
endmodule
