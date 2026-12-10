`timescale 1ns/1ps
`include "boot_profile.vh"
module ad7606_setpoint_map (
    input  wire sys_clk, sys_rst_n,
    input  wire signed [17:0] ch1_raw18,
    input  wire adc2_valid_pulse,
    input  wire digital_mode, digital_write, flush,
    input  wire [15:0] digital_uw,
    output reg [15:0] target_uw,
    output reg  [13:0] sp_analog,
    output reg  sp_valid_out
);
    `include "setpoint_inv_nodes_20261020.vh"
    // CH1 carries the loaded voltage. Reconstruct Zotino command from
    // the two ADC codes at 0 V and 10 V. This is not a cable detector.
    localparam signed [17:0] RAW_ZERO = `CH1_ZERO, RAW_FULL = `CH1_FULL;
    localparam [23:0] GAIN10 = `CH1_GAIN10_Q22, GAIN1 = `CH1_GAIN1_Q25;
    // Unsigned modular subtraction is exact in the interior, even for
    // a negative measured zero. Both exterior regions are clamped below.
    wire [17:0] delta = ch1_raw18 - RAW_ZERO;
    wire [41:0] power10 = delta * GAIN10 + 42'd2097152;
    wire [41:0] power1 = delta * GAIN1 + 42'd16777216;
    wire [18:0] analog_units = ch1_raw18 <= RAW_ZERO ? 19'd0 :
        ch1_raw18 >= RAW_FULL ? 19'd400000 : power10[40:22];
    wire [15:0] analog_uw = ch1_raw18 <= RAW_ZERO ? 16'd0 :
        ch1_raw18 >= RAW_FULL ? 16'd40000 : power1[40:25];
    wire sample = digital_mode ? digital_write : adc2_valid_pulse;
    reg [18:0] p_units;
    reg valid1, valid2;

    // Decode interval boundaries in parallel. Exactly one interval supplies
    // the base and gain, including the shortened first interval at zero power.
    wire [30:0] above_start;
    assign above_start[30] = 1'b0;
    wire [29:0] selected = above_start[29:0] & ~above_start[30:1];
    wire [79:0] fields [0:29];
    genvar g;
    generate for (g = 0; g < 30; g = g + 1) begin : boundaries
        localparam [83:0] NODE = inv_node(g);
        assign above_start[g] = p_units >= NODE[83:65];
        assign fields[g] = NODE[79:0] & {80{selected[g]}};
    end endgenerate
    reg [79:0] node;
    integer i;
    always @* begin
        node = 0;
        for (i = 0; i < 30; i = i + 1)
            node = node | fields[i];
    end

    reg [14:0] offset;
    reg [41:0] base_q28;
    reg [22:0] gain_q28;
    wire [42:0] y_q28 = base_q28 + offset * gain_q28;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            target_uw <= 0;
            valid1 <= 0;
            valid2 <= 0;
            sp_valid_out <= 0;
            p_units <= 0;
            offset <= 0;
            base_q28 <= 0;
            gain_q28 <= 0;
            sp_analog <= `BOOT_SETPOINT;
        end else if (flush) begin
            valid1 <= 0;
            valid2 <= 0;
            sp_valid_out <= 0;
        end else begin
            valid1 <= sample;
            valid2 <= valid1;
            sp_valid_out <= valid2;
            if (sample) begin
                p_units <= digital_mode ? digital_uw * 19'd10 : analog_units;
                target_uw <= digital_mode ? digital_uw : analog_uw;
            end
            if (valid1) begin
                // All intervals are shorter than 2^15, even across a 15-bit wrap.
                offset <= p_units[14:0] - node[79:65];
                base_q28 <= node[64:23];
                gain_q28 <= node[22:0];
            end
            if (valid2) sp_analog <= y_q28[42] ? 14'h3FFF : y_q28[41:28];
        end
    end
endmodule
