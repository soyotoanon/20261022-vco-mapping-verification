`timescale 1ns/1ps
`include "hw_params.vh"
`include "boot_profile.vh"
// Independent CH2 controller. UART addresses 0x40..0x4f, write command 0x11. Reset selects automatic analog control.
// 0x40 commands: 0=off, D502=digital, A502=resume analog, A5B2=arm digital.
// 0x41 flags [0] armed [1] analog [2] ready [3] running [4] frozen
// [5] dark [6] startup timeout [7] reference fault [8] output limit
// [9] integral limit [10] PD at rail [11] calibrated [12] main ADC clock changed [13] return to zero after trip.
module second_loop #(
    parameter integer LOSS_LOG2 = 8
)(
    input wire clk,rst_n,tick,clock_ok,
    input wire [13:0] pd,dac_now,
    input wire signed [17:0] raw,
    input wire raw_valid,ref_fault,
    input wire we,
    input wire [3:0] addr,
    input wire [15:0] wdata,
    output reg [15:0] rdata,
    output wire read_ch2,
    output wire [13:0] drive
);
    reg armed,analog_mode,has_command,neutral;
    reg [13:0] dark,full,command,ceiling;
    reg [15:0] kp,ki;
    reg [15:0] full_uw;
    reg saw_pd,rail,trip;
    wire calibrated = full > dark && full_uw != 0;
    wire config_write = we && !armed;
    wire select = we && addr==0 && (wdata==16'hA502 || wdata==16'hD502);
    wire command_write = we && addr==2 && !analog_mode && wdata<=16383 && (wdata==0 || wdata>dark);
    wire fresh = analog_mode && raw_valid && !ref_fault;
    assign read_ch2 = analog_mode;
    // Convert the loaded Zotino voltage to a Q19 fraction before the independent PD map.
    // A command of 0 V or an inactive gate corresponds to the dark code.
    wire valid_span = full>dark;
    wire [13:0] span = full-dark;
    wire signed [17:0] gated;
    analog_gate #(.ON_CODES(`CH2_WAKE), .OFF_CODES(`CH2_SLEEP)) u_gate2(.clk(clk),.rst_n(rst_n),.flush(!analog_mode || ref_fault || select),
                        .valid(fresh),.raw(raw),.gated(gated));
    localparam signed [17:0] ZERO2 = `CH2_ZERO, MAX2 = `CH2_REF_FULL;
    localparam [17:0] GAIN2 = `CH2_GAIN_Q34;
    wire [16:0] delta2 = gated[16:0] - ZERO2[16:0];
    wire [34:0] scaled = delta2 * GAIN2 + 35'd16384;
    wire [19:0] fraction = gated<=ZERO2 ? 20'd0 : gated>=MAX2 ? 20'd524288 : scaled[34:15];
    reg [19:0] fraction_q;
    reg accepted;
    reg [33:0] product;
    reg pending,analog_valid;
    reg [13:0] mapped;
    wire [33:0] rounded = product + 34'd262144;
    wire [13:0] target = analog_mode ? mapped : command;
    wire ready = analog_mode ? (analog_valid && valid_span && !ref_fault) : has_command;
    wire enable = armed && !trip && ready && clock_ok && saw_pd && !rail && target>dark;
    wire arm_request = we && addr==0 && wdata==16'hA5B2;
    wire stop = we && addr==0 && !arm_request;
    wire pd_bad = rail || (tick && (pd==0 || pd==16383));
    wire auto_select = select && wdata==16'hA502;
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin
            saw_pd<=0; rail<=0;
            armed<=1; analog_mode<=1; neutral<=0; has_command<=0; trip<=0;
            command<=0; dark<=`CH2_DARK; full<=`CH2_FULL; full_uw<=`CH2_UW;
            kp<=`CH2_BOOT_KP; ki<=`CH2_BOOT_KI; ceiling<=`DAC_VCO_MAX;
        end else begin
            if(tick) begin saw_pd<=1; rail<=pd==0 || pd==16383; end
            if(stop) begin
                armed<=auto_select;
                analog_mode<=auto_select;
                has_command<=0;
                trip<=0;
                if(auto_select) neutral<=0;
            end else if(analog_mode) begin
                // Power-up and a zero target may have no valid PD input yet.
                // Inhibit drive until the first conversion. A fault during
                // active control needs a clean zero before the next target.
                if (armed && analog_valid && mapped>dark &&
                    (ref_fault || !clock_ok || pd_bad)) trip<=1;
                else if (ready && mapped<=dark && clock_ok) trip<=0;
            end else if(!clock_ok || pd_bad) armed<=0;
            else if(arm_request) begin
                armed<=ready && saw_pd;
                if(ready && saw_pd) neutral<=0;
            end
            if(command_write) begin command<=wdata[13:0]; has_command<=1; end
            if(config_write) case(addr)
                4'h6: if(wdata[15]) kp<=wdata;
                4'h7: if(wdata[15]) ki<=wdata;
                4'h8: if(wdata<=16370) begin dark<=wdata[13:0]; has_command<=0; end
                4'h9: if(wdata<=16383) full<=wdata[13:0];
                4'hA: if(wdata==`DAC_CODE_MID || wdata==`DAC_VCO_MIN)
                    neutral<=wdata==`DAC_CODE_MID;
                4'hB: if(wdata>`DAC_VCO_MIN && wdata<=`DAC_VCO_MAX) ceiling<=wdata[13:0];
                4'hC: if(wdata<=40000) full_uw<=wdata;
                default: ;
            endcase
        end
    end
    always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin accepted<=0; pending<=0; analog_valid<=0; fraction_q<=0; product<=0; mapped<=0; end
        else if(select || !analog_mode || ref_fault || !valid_span ||
                (config_write && (addr==8 || addr==9 || addr==12))) begin
            accepted<=0; pending<=0; analog_valid<=0;
        end else begin
            accepted<=fresh;
            if(fresh) fraction_q<=fraction;
            pending<=accepted;
            if(accepted) product<=fraction_q*span;
            if(pending) begin mapped<=dark+rounded[32:19]; analog_valid<=1; end
        end
    end
    wire frozen,lost,timeout,sat,ilim;
    wire [13:0] out_code;
    wire signed [15:0] err;
    reg was_enabled,was_timeout;
    reg [13:0] sp;
    wire start = enable && (!was_enabled || (was_timeout && !timeout));
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin was_enabled<=0; was_timeout<=0; sp<=0; end
        else begin
            was_enabled<=enable; was_timeout<=timeout;
            if(tick) begin
                if(!enable || timeout) sp<=pd;
                else if(!frozen) sp<=target;
            end
        end
    end
    monitor #(.LOSS_LOG2(LOSS_LOG2)) guard(
        .sys_clk(clk),.sys_rst_n(rst_n),.tick(tick),.enable(enable),
        .adc_code(pd),.target(target),.dark_code(dark),.light_th({2'b00,dark}+16'd8),
        .frozen(frozen),.light_lost(lost),.startup_timeout(timeout));
    pi_ctrl u_pi2(
        .sys_clk(clk),.sys_rst_n(rst_n),.tick(tick),.enable(enable),
        .clr_i(1'b0),.set_valid(start),.start_low(start),.y_code(pd),.sp_code(sp),
        .bias_code(14'd10000),.kp_shift(kp),.ki_shift(ki),.i_clamp(32'h00800000),
        .out_min(`DAC_VCO_MIN),.out_max(ceiling),.dir_pol(1'b1),.freeze(frozen),
        .out_code(out_code),.err(err),.integ(),.i_at_limit(ilim),.out_at_limit(sat));
    wire [13:0] standby = neutral ? `DAC_CODE_MID : `DAC_VCO_MIN;
    assign drive = !armed ? standby :
        !enable || start || timeout ? `DAC_VCO_MIN : out_code;
    wire [15:0] flags = {2'b0,trip,!clock_ok,calibrated,rail,enable && ilim,enable && sat,
        analog_mode && ref_fault,timeout,lost,frozen,enable && !frozen,ready,analog_mode,armed};
    always @* case(addr)
        0: rdata={15'b0,armed};
        1: rdata=flags;
        2: rdata=ready ? {2'b00,target} : 0;
        3: rdata={2'b00,pd};
        4: rdata={2'b00,dac_now};
        5: rdata=err;
        6: rdata=kp;
        7: rdata=ki;
        8: rdata={2'b00,dark};
        9: rdata={2'b00,full};
        10: rdata={2'b00,standby};
        11: rdata={2'b00,ceiling};
        12: rdata=full_uw;
        13: rdata=raw[17:2]; // signed ADC reading, 16 most significant bits
        14: rdata=16'hF628;
        default: rdata=0;
    endcase
endmodule
