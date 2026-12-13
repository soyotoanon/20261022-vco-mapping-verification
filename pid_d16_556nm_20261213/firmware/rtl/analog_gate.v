`timescale 1ns/1ps
`include "boot_profile.vh"
// A driven zero is standby. High impedance is NOT a zero or a disconnect flag.
// Apply hysteresis to each new target sample, never the PD feedback samples.
module analog_gate #(parameter integer ZERO=0,
                     parameter integer ON_CODES=`WAKE_CODES,
                     parameter integer OFF_CODES=`SLEEP_CODES)(
    input wire clk, rst_n, flush, valid,
    input wire signed [17:0] raw,
    output wire signed [17:0] gated
);
    localparam signed [18:0] WAKE=ON_CODES, SLEEP=OFF_CODES; // Absolute ADC pin voltage, not the loaded-source intercept.
    reg active;
    wire signed [18:0] value={raw[17],raw};
    wire run=(value>=WAKE) || (active && value>SLEEP);
    always @(posedge clk or negedge rst_n)
        if (!rst_n) active<=0;
        else if (flush) active<=0;
        else if (valid) active<=run;
    assign gated=run ? raw : ZERO;
endmodule
