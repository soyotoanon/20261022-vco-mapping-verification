`timescale 1ns/1ps
`include "hw_params.vh"
// AD9767 dual port. A change on either port cannot queue or retime the other.
module dac_drv (
    input wire sys_clk, sys_rst_n,
    input wire [13:0] data1, data2,
    output wire [13:0] da1_data,
    output wire da1_clk,da1_wrt,
    output wire [13:0] da2_data,
    output wire da2_clk,da2_wrt,
    output wire [13:0] dac_snapshot,
    output wire [13:0] dac_snapshot2
);
    dac_port lane1(sys_clk,sys_rst_n,data1,da1_data,da1_clk,da1_wrt,dac_snapshot);
    dac_port lane2(sys_clk,sys_rst_n,data2,da2_data,da2_clk,da2_wrt,dac_snapshot2);
endmodule

module dac_port (
    input wire sys_clk, sys_rst_n,
    input wire [13:0] requested,
    output reg [13:0] pins,
    output reg dac_clk, wrt,
    output reg [13:0] snapshot
);
    reg [1:0] phase;
    reg initial_write;
    wire [13:0] bounded = requested < `DAC_VCO_MIN ? `DAC_VCO_MIN :
                          requested > `DAC_VCO_MAX ? `DAC_VCO_MAX : requested;
    // Data, WRT and CLK are separated by 20 ns. One initial write, then
    // only changes. Above 12.5 MSPS intermediate codes may be coalesced.
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            pins <= `DAC_CODE_MID; snapshot <= `DAC_CODE_MID;
            phase <= 0; wrt <= 0; dac_clk <= 0; initial_write <= 1;
        end else case (phase)
            0: if (initial_write || pins != bounded) begin
                pins <= bounded; initial_write <= 0; phase <= 1;
            end
            1: begin wrt <= 1; phase <= 2; end
            2: begin wrt <= 0; dac_clk <= 1; snapshot <= pins; phase <= 3; end
            3: begin dac_clk <= 0; phase <= 0; end
        endcase
    end
endmodule