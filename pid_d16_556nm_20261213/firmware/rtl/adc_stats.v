`timescale 1ns/1ps
// Block statistics. Min/max track all samples since reset or clear.
module adc_stats #(
    parameter integer LOG2_W = 5,      // log2_n 端口的位宽（可表示的最大窗口指数 2^LOG2_W-1）
    parameter integer SUM_W  = 46
) (
    input  wire                 sys_clk,
    input  wire                 sys_rst_n,
    input  wire                 tick,
    input  wire                 enable,
    input  wire                 clr,          // 清零累加器与极值（接 CTRL[10]）
    input  wire [LOG2_W-1:0]    log2_n,       // 窗口 = 2^log2_n 个样本
    input  wire [13:0]          sample,       // ADC 码
    output reg  [SUM_W-1:0]     sum_out,
    output reg  [SUM_W-1:0]     var_out,
    output reg  [15:0]          mean,         // 码域均值
    output reg  [15:0]          var_q4,       // 方差 × 16，保 4 位小数
    output reg  [13:0]          min_code,
    output reg  [13:0]          max_code
);

    // N is a power of two. Keep both sums exact until the subtraction.
    // VAR_Q4 = floor(16 * (N*sum(x*x) - sum(x)^2) / N^2).
    localparam W = 2*SUM_W;
    reg [LOG2_W-1:0] window_log;
    reg [SUM_W-1:0] count, acc_sum;
    reg [W-1:0] acc_sq;
    wire restart = window_log != log2_n;
    wire [SUM_W-1:0] last = ({{(SUM_W-1){1'b0}},1'b1} << log2_n) - 1'b1;
    wire [27:0] square = sample * sample;
    wire [SUM_W-1:0] sum_next = (restart ? 0 : acc_sum) + sample;
    wire [W-1:0] sq_next = (restart ? 0 : acc_sq) + square;
    wire complete = (restart ? 0 : count) == last;
    reg [3:0] valid;
    reg [LOG2_W-1:0] n0,n1,n2;
    reg [SUM_W-1:0] s0,s1,s2,s3;
    reg [W-1:0] q0,scaled_q,squared_s,numerator;
    reg [W+3:0] variance;
    reg [15:0] mean1,mean2,mean3;

    // Pipelined independently of feedback. All three results refer to one window.
    always @(posedge sys_clk) begin
        if (enable && tick && complete) begin
            s0 <= sum_next; q0 <= sq_next; n0 <= log2_n;
        end
        s1 <= s0; s2 <= s1; s3 <= s2;
        n1 <= n0; n2 <= n1;
        mean1 <= s0 >> n0; mean2 <= mean1; mean3 <= mean2;
        scaled_q <= q0 << n0;
        squared_s <= s0 * s0;
        numerator <= scaled_q - squared_s;
        variance <= {numerator,4'b0} >> {n2,1'b0};
    end

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            window_log <= 0; count <= 0; acc_sum <= 0; acc_sq <= 0; valid <= 0;
            sum_out <= 0; var_out <= 0; mean <= 0; var_q4 <= 0;
            min_code <= 14'h3fff; max_code <= 0;
        end else if (clr) begin
            window_log <= 0; count <= 0; acc_sum <= 0; acc_sq <= 0; valid <= 0;
            sum_out <= 0; var_out <= 0; mean <= 0; var_q4 <= 0;
            min_code <= 14'h3fff; max_code <= 0;
        end else begin
            valid <= {valid[2:0], enable && tick && complete};
            if (enable && tick) begin
                window_log <= log2_n;
                count <= complete ? 0 : (restart ? 1 : count+1'b1);
                acc_sum <= complete ? 0 : sum_next;
                acc_sq <= complete ? 0 : sq_next;
                if (sample < min_code) min_code <= sample;
                if (sample > max_code) max_code <= sample;
            end
            if (valid[3]) begin
                sum_out <= s3; mean <= mean3;
                var_out <= variance[SUM_W-1:0];
                var_q4 <= |variance[W+3:16] ? 16'hffff : variance[15:0];
            end
        end
    end
endmodule
