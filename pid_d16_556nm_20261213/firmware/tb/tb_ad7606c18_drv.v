`timescale 1ns/1ps
// Pin-level model shared by the driver and top-level benches. It latches the
// source at CONVST, updates writable registers on WR rising, and only drives RD.
module ad7606c18_model #(
    parameter integer BUSY_CYCLES = 32
) (
    input wire clk, rst_n, reset, cs_n, wr_n, rd_n, convst,
    inout wire [15:0] db,
    input wire signed [17:0] source,
    input wire [1:0] busy_mode,       // 0 normal, 1 missing rise, 2 missing fall
    input wire [1:0] frst_pattern,     // first and second read strobes
    input wire [4:0] corrupt_read,    // ID, range, bandwidth, oversampling
    output reg busy,
    output wire frstdata
);
    reg conversion_mode, wr_prev, rd_prev, conv_prev;
    reg [1:0] word_index;
    reg [6:0] read_address;
    reg [7:0] range_reg, bw_reg, os_reg, reply;
    reg [17:0] captured, captured2;
    reg signed [17:0] source2=0;
    reg bad_second=0;
    integer busy_left;
    always @* begin
        case (read_address)
            7'h2F: reply = corrupt_read[3] ? 8'h22 : 8'h32;
            7'h03: reply = range_reg ^ {7'b0, corrupt_read[2]};
            7'h07: reply = bw_reg ^ {7'b0, corrupt_read[1]};
            7'h08: reply = os_reg ^ {7'b0, corrupt_read[0]};
            default: reply = 8'hxx;
        endcase
    end
    wire driving = !cs_n && !rd_n;
    // Data and FRSTDATA may be up to 30 ns late (ADI Rev B Table 4).
    // FRSTDATA changes on RD falling edges and remains driven until CS rises.
    assign #(30,30,25) db = !driving ? 16'hzzzz : !conversion_mode ? {corrupt_read[4],read_address,reply} :
                word_index == 0 ? captured[17:2] :
                word_index == 1 ? {captured[1:0], 14'h2A55} :
                word_index == 2 ? captured2[17:2] : {captured2[1:0], 14'h155A};
    reg first_flag;
    always @(negedge rd_n) if (!cs_n) first_flag <= #30 (word_index == 0 ? frst_pattern[1] : word_index == 1 ? frst_pattern[0] : bad_second);
    assign frstdata = cs_n || !conversion_mode ? 1'bz : first_flag;

    always @(negedge clk) begin
        if (!rst_n || reset) begin
            conversion_mode <= 0;
            wr_prev <= 1;
            rd_prev <= 1;
            conv_prev <= 0;
            range_reg <= 0;
            bw_reg <= 0;
            os_reg <= 8'hFF;
            read_address <= 0;
            word_index <= 0;
            captured <= 0;
            busy <= 0;
            busy_left <= 0;
        end else begin
            wr_prev <= wr_n;
            rd_prev <= rd_n;
            conv_prev <= convst;
            if (!cs_n && !wr_prev && wr_n) begin
                if (db == 0) conversion_mode <= 1;
                else if (db[15]) read_address <= db[14:8];
                else case (db[14:8])
                    7'h03: range_reg <= db[7:0];
                    7'h07: bw_reg <= db[7:0];
                    7'h08: os_reg <= db[7:0];
                    default: $fatal(1, "Unexpected AD7606 write address %h", db);
                endcase
            end
            if (convst && !conv_prev && !busy) begin
                if (!conversion_mode) $fatal(1, "CONVST in register mode");
                captured <= source; captured2 <= source2;
                word_index <= 0;
                busy <= busy_mode != 1;
                busy_left <= BUSY_CYCLES;
            end else if (busy && busy_mode != 2) begin
                if (busy_left == 1) busy <= 0;
                busy_left <= busy_left - 1;
            end
            if (conversion_mode && rd_n && !rd_prev) word_index <= word_index + 1'b1;
        end
    end
endmodule

module tb_ad7606c18_drv;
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
        .read_ch2(1'b0), .sys_clk(clk), .sys_rst_n(rst_n), .ad7606_db(db), .ad7606_os(os),
        .ad7606_convst(convst), .ad7606_stby_n(stby_n), .ad7606_wr_n(wr_n),
        .ad7606_reset(reset), .ad7606_rd_n(rd_n), .ad7606_cs_n(cs_n),
        .ad7606_busy(busy), .ad7606_frstdata(frstdata), .ch1_raw18(raw),
        .adc2_valid_pulse(valid), .adc2_ready(ready), .adc2_fault(fault),
        .frstdata_ok(frst_ok), .cfg_ok(cfg_ok), .id_reg(id_reg), .range_rb(range_rb),
        .bw_rb(bw_rb), .os_rb(os_rb)
    );
    ad7606c18_model adc(clk, rst_n, reset, cs_n, wr_n, rd_n, convst, db,
                        source, busy_mode, frst_pattern, corrupt_read, busy, frstdata);

    function [15:0] expected_frame(input integer index);
        case (index)
            0: expected_frame=16'hAF00;
            1: expected_frame=16'h0344;
            2: expected_frame=16'h0703;
            3: expected_frame=16'h0800;
            4: expected_frame=16'h8300;
            5: expected_frame=16'h8700;
            6: expected_frame=16'h8800;
            7: expected_frame=16'h0000;
            default: expected_frame=16'hxxxx;
        endcase
    endfunction
    integer cycle=0, frames, reads, pulses, cs_start, cs_end;
    integer wr_start, wr_end, rd_start, rd_end, conv_start, samples;
    reg prev_cs, prev_wr, prev_rd, prev_conv, prev_valid, wrote, pending_read;
    always @(negedge clk) begin
        cycle=cycle+1;
        if (os !== 3'b111 || stby_n !== 1) $fatal(1,"Software mode/standby pins");
        if ((!rst_n || reset || !rd_n || convst || cs_n || conv_start>=0) && dut.db_oe !== 0)
            $fatal(1,"FPGA driving the bus during reset, idle or read");
        if (dut.db_oe && adc.driving) $fatal(1,"DB contention");
        if (dut.db_oe && db !== dut.db_out) $fatal(1,"DB contention after ADC release");
        if (!rst_n) begin
            frames=0; reads=0; pulses=0; samples=0; pending_read=0; wrote=0;
            conv_start=-10000; cs_end=-10000;
        end else begin
            if (!cs_n && prev_cs) begin
                if (cycle-cs_end < 2) $fatal(1,"Missing CS turnaround");
                cs_start=cycle; pulses=0; wrote=0;
            end
            if (!wr_n) begin
                if (cs_n || !rd_n || !dut.db_oe || pending_read || frames>=8 ||
                    db !== expected_frame(frames)) $fatal(1,"Invalid write frame %0d: %h",frames,db);
                if (prev_wr) wr_start=cycle;
            end
            if (wr_n && !prev_wr) begin
                if (frames && cycle-wr_end<9) $fatal(1,"WR period below 180 ns");
                if (cycle-wr_start!=3 || db!==expected_frame(frames)) $fatal(1,"WR pulse/data hold");
                wrote=1; wr_end=cycle; frames=frames+1; pending_read=db[15];
            end
            if (!cs_n && wrote && (!dut.db_oe || db!==expected_frame(frames-1)))
                $fatal(1,"Command changed before CS released");
            if (!rd_n && prev_rd) begin
                if (cs_n || !wr_n || dut.db_oe) $fatal(1,"Invalid read ownership");
                if (pulses==0 && cycle-cs_start!=1) $fatal(1,"CS setup before RD");
                if (pulses==1 && cycle-rd_end!=2) $fatal(1,"CH1 inter-word gap");
                if (conv_start<0 && (!pending_read || pulses!=0)) $fatal(1,"Unexpected register read");
                rd_start=cycle; pulses=pulses+1;
            end
            if (rd_n && !prev_rd) begin
                if (cycle-rd_start != 4) $fatal(1,"RD low width");
                rd_end=cycle;
            end
            if (cs_n && !prev_cs) begin
                cs_end=cycle;
                if (wrote) begin
                    if (cycle-wr_end!=2 || pulses!=0) $fatal(1,"Invalid end of write frame");
                end else if (conv_start<0) begin
                    if (pulses!=1 || cycle-rd_end!=1) $fatal(1,"Invalid register read frame");
                    pending_read=0; reads=reads+1;
                end else if (pulses!=2 || cycle-rd_end!=1) $fatal(1,"Invalid CH1 read frame");
            end
            if (convst && !prev_conv) begin
                if (frames!=8 || reads!=4 || cycle-conv_start<50 || !cs_n || !rd_n || !wr_n)
                    $fatal(1,"CONVST before configuration or period complete");
                if (conv_start<0 && cycle-cs_end!=8) $fatal(1,"Exit register mode delay");
                conv_start=cycle;
            end
            if (!convst && prev_conv && cycle-conv_start!=3) $fatal(1,"CONVST width");
            if (valid) begin
                if (prev_valid || !ready || fault) $fatal(1,"Invalid completion status");
                samples=samples+1;
            end
        end
        prev_cs=cs_n; prev_rd=rd_n; prev_wr=wr_n; prev_conv=convst; prev_valid=valid;
    end

    task sample(input signed [17:0] value, input [1:0] flags);
        begin
            @(negedge clk); #2; source=value; frst_pattern=flags;
            @(posedge convst);
            if (flags != 2'b10) begin
                @(posedge cs_n); #1;
                if (valid || ready || !fault || frst_ok || raw===value) $fatal(1,"Bad FRSTDATA accepted");
            end else begin
            @(posedge valid); #1;
            if (raw!==value || frst_ok!==(flags==2'b10) || ready!==1 || fault!==0)
                $fatal(1,"CH1 expected %0d got %0d, FRSTDATA %b/%b",value,raw,flags,frst_ok);
            end
        end
    endtask
    task watchdog(input [1:0] mode);
        integer count_before;
        time launched;
        begin
            @(negedge clk); #2; busy_mode=mode; source=18'sd321; count_before=samples;
            @(posedge convst); launched=$time;
            @(posedge fault); #1;
            if ($time-launched < 2000 || $time-launched > 2100 || samples!=count_before ||
                !cs_n || !rd_n || !wr_n || dut.db_oe) $fatal(1,"BUSY watchdog mode %d",mode);
            // A stuck-high BUSY can fall during the retry. Only a fresh conversion counts.
            repeat(5) @(negedge clk); #2; busy_mode=0; source=-18'sd12345;
            @(posedge valid); #1;
            if (raw!==-18'sd12345 || fault!==0 || frst_ok!==1)
                $fatal(1,"Watchdog retry accepted a stale sample");
        end
    endtask
    // Verify production counter widths and constants independently of SIM_FAST.
    ad7606c18_drv cold(.read_ch2(1'b0),.sys_clk(clk), .sys_rst_n(rst_n), .ad7606_busy(1'b0), .ad7606_frstdata(1'b0));
    integer n;
    initial begin
        repeat(2) @(negedge clk);
        if (cold.remaining < 499999 || cold.remaining + cold.RECOVERY_CYCLES <= 100000000 ||
            cold.RESET_CYCLES < 160 || cold.RECOVERY_CYCLES < 13700)
            $fatal(1,"Production cold start shorter than ADI Rev B Table 3");
        @(negedge clk); #2; rst_n=1;
        for (n=1; n<46; n=n+1) begin
            @(posedge clk); #1;
            if (reset !== (n>=16 && n<26) || {cs_n,wr_n,rd_n,convst} !== 4'b1110 ||
                db !== 16'hzzzz) $fatal(1,"Power settle/reset/recovery cycle %0d",n);
        end
        @(posedge clk); #1;
        if (cs_n!==0 || db!==16'hAF00) $fatal(1,"First command after reset recovery");
        sample(18'sh12345,2'b10);
        if ({id_reg,range_rb,bw_rb,os_rb}!==32'h32440300 || cfg_ok!==1)
            $fatal(1,"Configuration readback");
        sample(0,2'b10); sample(-18'sd37,2'b10);
        sample(18'sh20000,2'b10); sample(18'sh1ffff,2'b10);
        sample(18'sd2,2'b00); sample(18'sd3,2'b11); sample(18'sd1,2'b10);
        watchdog(1); watchdog(2);
        for (n=0; n<5; n=n+1) begin
            @(negedge clk); #2; rst_n=0; corrupt_read=5'b00001 << n;
            repeat(3) @(negedge clk); #2; rst_n=1;
            repeat (400) begin
                @(negedge clk);
                if (valid || convst || ready) $fatal(1,"Invalid config reached acquisition");
            end
            if (cfg_ok!==0 || !fault) $fatal(1,"Corrupted readback %0d accepted",n);
        end
        $display("REVISION_PASS ad7606c18_drv");
        $finish;
    end
    initial begin #1000000; $fatal(1,"driver test timeout"); end
endmodule
