`timescale 1ns / 1ps
// ============================================================================
//  ctrl_tick.v —— 控制周期发生器
//
//  产生一个"每个控制周期一个 sys_clk 宽"的脉冲 tick。
//  F628 用于旧版扰动、测试波形、扫描、心跳和串口上传。
//  两路 PI 分别由 adc_valid1 / adc_valid2 触发。修改 CTRL_HALF 不会改变 PI 更新率。
// ============================================================================
module ctrl_tick #(
    parameter integer CNT_W = 25
) (
    input  wire                  sys_clk,
    input  wire                  sys_rst_n,
    input  wire [CNT_W-1:0]      half,       // 半周期计数：周期 = SYS_CLK*2*(half+1)
    output reg                   tick        // 每周期一个 sys_clk 宽的脉冲
);

    reg [CNT_W-1:0] cnt;
    reg             phase;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            cnt   <= {CNT_W{1'b0}};
            phase <= 1'b0;
            tick  <= 1'b0;
        end else begin
            tick <= 1'b0;
            if (cnt == {CNT_W{1'b0}}) begin
                cnt   <= half;          // 半周期到，翻转相位
                phase <= ~phase;
                if (phase) tick <= 1'b1; // 后半周期结束 ⇒ 一个完整控制周期
            end else begin
                cnt <= cnt - 1'b1;
            end
        end
    end

endmodule
