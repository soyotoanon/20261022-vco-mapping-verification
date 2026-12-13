`timescale 1ns / 1ps
`include "hw_params.vh"
// ADC codes are normalized unsigned offset binary. Error is signed.
// u[n] = clip(bias + direction*(Kp*e[n] + I[n] + D[n])). I is signed Q9.
// Ki is a DISCRETE gain per valid sample, not a gain per second.
module pid_ch1 (
 input wire [10:0] d_cfg,
 input wire sys_clk, sys_rst_n, tick, enable, clr_i, set_valid,
 input wire [13:0] y_code, sp_code, bias_code,
 input wire [15:0] kp_shift, input wire [15:0] ki_shift,
 input wire [31:0] i_clamp,
 input wire [13:0] out_min, out_max,
 input wire dir_pol, freeze,
 output reg [13:0] out_code,
 output reg signed [15:0] err,
 output reg signed [31:0] integ,
 output reg i_at_limit, out_at_limit,
 input wire start_low
);
 // Two unsigned 14-bit codes differ by -16383..16383: signed 15 bits.
 wire signed [14:0] e15 = $signed({1'b0,sp_code}) - $signed({1'b0,y_code});
 wire signed [31:0] e32 = {{17{e15[14]}},e15};
 // Truncate magnitude, then restore sign: no negative-only rounding drift.
 wire [14:0] magnitude = e15[14] ? -e15 : e15;
 wire [13:0] emag = magnitude[13:0];
 wire [22:0] emag_q9 = {emag,9'd0};
 // bit15 selects fixed gain: P unsigned Q8, I unsigned Q15.
 (* use_dsp = "yes" *) wire [28:0] p_product = emag * kp_shift[14:0];
 (* use_dsp = "yes" *) wire [28:0] i_product = emag * ki_shift[14:0];
 wire signed [31:0] pmag = kp_shift[15] ? (p_product >> 8) : kp_shift >= 15 ? 0 : (emag >> kp_shift);
 wire signed [31:0] imag = ki_shift[15] ? (i_product >> 6) : ki_shift >= 23 ? 0 : (emag_q9 >> ki_shift);
 wire signed [31:0] prop = e32 < 0 ? -pmag : pmag;
 wire signed [31:0] istep = e32 < 0 ? -imag : imag;
 // Invalid signed clamp values saturate to the largest positive Q9 limit.
 wire signed [31:0] limit_i = i_clamp[31] ? 32'sh7fffffff : $signed(i_clamp);
 wire signed [31:0] ibase = integ > limit_i ? limit_i :
                                  integ < -limit_i ? -limit_i : integ;
 wire signed [31:0] iabs = ibase < 0 ? -ibase : ibase;
 wire signed [31:0] iout = ibase < 0 ? -(iabs >>> 9) : (iabs >>> 9);
 wire signed [31:0] term = prop + iout;
 // Filtered derivative on measured light only. x is a Q12 low-pass state.
 // x[n] = x[n-1] + 2^-L * (y[n]-x[n-1]), gain G = d_cfg[7:0]/32.
 // D contribution at n+1 = G*(x[n-1]-y[n]), with symmetric rounding.
 // A separate pipeline finishes in 3 clocks, before the next 6-clock ADC tick.
 // With G=0 all D state clears and the original PI path is unchanged.
 reg [25:0] lowpass;
 reg signed [22:0] diff_q8;
 reg signed [31:0] product_q13;
 reg signed [31:0] d_corr;
 reg primed;
 wire [25:0] meas = {y_code,12'd0};
 wire signed [26:0] delta = $signed({1'b0,meas}) - $signed({1'b0,lowpass});
 wire signed [26:0] lp_next = $signed({1'b0,lowpass}) + (delta >>> d_cfg[10:8]);
 wire signed [26:0] neg_delta = -delta;
 wire signed [8:0] gain = $signed({1'b0,d_cfg[7:0]});
 wire signed [31:0] rounded = product_q13 + (product_q13[31] ? 32'sd4095 : 32'sd4096);
 always @(posedge sys_clk or negedge sys_rst_n) begin
   if (!sys_rst_n) begin
     primed <= 0; lowpass <= 0; diff_q8 <= 0; product_q13 <= 0; d_corr <= 0;
   end else if (!enable || set_valid || clr_i || freeze || d_cfg[7:0]==0) begin
     primed <= 0; lowpass <= 0; diff_q8 <= 0; product_q13 <= 0; d_corr <= 0;
   end else begin
     if (tick) begin
       primed <= 1;
       lowpass <= primed ? lp_next[25:0] : meas;
       diff_q8 <= primed ? neg_delta[26:4] : 23'd0;
     end
     product_q13 <= diff_q8 * gain;
     d_corr <= rounded >>> 13;
   end
 end
 wire signed [31:0] bias_ext = $signed({1'b0,bias_code}) + (dir_pol ? d_corr : -d_corr);
 wire signed [31:0] u_pre = bias_ext + (dir_pol ? term : -term);
 // A reversed range collapses to out_min, rather than wrapping the output.
 wire [13:0] hi = out_max < out_min ? out_min : out_max;
 wire signed [31:0] lo32 = $signed({1'b0,out_min});
 wire signed [31:0] hi32 = $signed({1'b0,hi});
 wire [13:0] u_lim = u_pre > hi32 ? hi : u_pre < lo32 ? out_min : u_pre[13:0];
 wire [13:0] bias_lim = bias_code > hi ? hi : bias_code < out_min ? out_min : bias_code;
 wire signed [31:0] actuator_step = dir_pol ? istep : -istep;
 wire windup = (u_pre >= hi32 && actuator_step > 0) ||
               (u_pre <= lo32 && actuator_step < 0);
 wire signed [32:0] isum = {ibase[31],ibase} + {istep[31],istep};
 wire signed [32:0] lim33 = {1'b0,limit_i};
 wire signed [31:0] inext = windup ? ibase :
                              isum > lim33 ? limit_i :
                              isum < -lim33 ? -limit_i : isum[31:0];
 // Preload the integrator on analog start so bias + I initially equals
 // the lower drive limit. Gains and the steady-state bias remain unchanged.
 wire signed [14:0] start_delta = dir_pol ?
     $signed({1'b0,out_min}) - $signed({1'b0,bias_code}) :
     $signed({1'b0,bias_code}) - $signed({1'b0,out_min});
 wire signed [31:0] start_i = {{8{start_delta[14]}},start_delta,9'd0};
 always @(posedge sys_clk or negedge sys_rst_n) begin
   if (!sys_rst_n) begin
     out_code <= `DAC_CODE_MID; err <= 0; integ <= 0;
     out_at_limit <= 0;
   end else if (set_valid && start_low) begin
     out_code <= out_min;
     integ <= start_i > limit_i ? limit_i : start_i < -limit_i ? -limit_i : start_i;
     err <= 0; out_at_limit <= 1;
   end else begin
     if (set_valid) begin
       integ <= 0; out_code <= bias_lim; err <= 0;
       out_at_limit <= (bias_lim == out_min || bias_lim == hi);
     end else if (clr_i) begin
       integ <= 0;
     end else if (tick && enable && !freeze) begin
       err <= e32[15:0]; integ <= inext; out_code <= u_lim;
       out_at_limit <= (u_pre >= hi32 || u_pre <= lo32);
     end
     // Limits remain effective during hold/freeze and asynchronous config writes.
     if (out_code > hi) out_code <= hi;
     else if (out_code < out_min) out_code <= out_min;
     if (!set_valid && !clr_i && !(tick && enable && !freeze)) begin
       integ <= ibase;
     end
   end
 end
 // Observation only. Compare the registered state, not the entire next-state
 // arithmetic cone. Status settles one sys_clk after a normal integral update;
 // PI output, integral update, saturation and freeze retain their exact cadence.
 always @(posedge sys_clk or negedge sys_rst_n) begin
   if (!sys_rst_n) i_at_limit <= 0;
   else if (set_valid || clr_i) i_at_limit <= (limit_i == 0);
   else i_at_limit <= (integ >= limit_i || integ <= -limit_i);
 end
endmodule
