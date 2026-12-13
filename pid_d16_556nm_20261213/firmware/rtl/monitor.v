`timescale 1ns/1ps
`include "boot_profile.vh"
// First dark sample after acquisition holds the PI immediately. The long
// window qualifies the alarm only. A cold start must be able to acquire light.
module monitor #(
    parameter integer LOSS_LOG2 = 8
) (
    input wire sys_clk, sys_rst_n, tick, enable,
    input wire [13:0] adc_code, target, dark_code,
    input wire [15:0] light_th,
    output wire frozen,
    output reg light_lost, startup_timeout
);
    reg acquired, holding;
    // Preserve F626 dark and bright durations, rounded up to 120 ns steps.
    localparam integer DARK_SAMPLES = ((1 << LOSS_LOG2) * 5 + 2) / 3;
    localparam integer GOOD_SAMPLES = (8 * 5 + 2) / 3;
    reg [$clog2(DARK_SAMPLES)-1:0] dark_count;
    reg [$clog2(GOOD_SAMPLES)-1:0] good_count;
    // Keep the trip and recovery levels reachable at the bottom of the
    // calibrated range. LIGHT_TH=0 explicitly disables optical monitoring.
    wire [14:0] midpoint = ({1'b0,target} + {1'b0,dark_code} + 15'd1) >> 1;
    wire [13:0] threshold = light_th[13:0] < midpoint ? light_th[13:0] : midpoint[13:0];
    wire [14:0] recovery = {1'b0,threshold} + 15'd4;
    wire [13:0] release_level = recovery > target ? target : recovery[13:0];
    wire watch = light_th[13:0] != 0;
    wire dark = adc_code < threshold;
    wire bright = adc_code >= release_level;
    assign frozen = enable && watch && (startup_timeout || holding || (acquired && dark));
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            acquired <= 0; holding <= 0; light_lost <= 0; startup_timeout <= 0;
            dark_count <= 0; good_count <= 0;
        end else if (!enable || !watch) begin
            acquired <= 0; holding <= 0; light_lost <= 0; startup_timeout <= 0;
            dark_count <= 0; good_count <= 0;
        end else if (tick) begin
            if (startup_timeout) begin
                if (!bright) good_count <= 0;
                else if (good_count == GOOD_SAMPLES-1) begin
                    startup_timeout <= 0; light_lost <= 0; acquired <= 1; dark_count <= 0;
                end else good_count <= good_count + 1'b1;
            end else if (dark) begin
                good_count <= 0;
                if (acquired) holding <= 1;
                if (dark_count == DARK_SAMPLES-1) begin
                    light_lost <= 1;
                    if (!acquired) startup_timeout <= 1;
                end else dark_count <= dark_count + 1'b1;
            end else begin
                dark_count <= 0;
                if (!bright) good_count <= 0;
                else if (good_count == GOOD_SAMPLES-1) begin
                    acquired <= 1;
                    holding <= 0;
                    light_lost <= 0;
                end else good_count <= good_count + 1'b1;
            end
        end
    end
endmodule
