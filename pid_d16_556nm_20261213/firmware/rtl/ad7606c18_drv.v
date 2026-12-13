`timescale 1ns/1ps
module ad7606c18_drv #(
    parameter integer SIM_FAST = 0
) (
    input  wire sys_clk, sys_rst_n,
    inout  wire [15:0] ad7606_db,
    output wire [2:0] ad7606_os,
    output wire ad7606_stby_n, ad7606_convst,
    output reg  ad7606_reset, ad7606_cs_n, ad7606_wr_n, ad7606_rd_n,
    input  wire ad7606_busy, ad7606_frstdata,
    input wire read_ch2,
    output reg signed [17:0] ch2_raw18,
    output reg ch2_valid, ch2_fault,
    output reg signed [17:0] ch1_raw18,
    output reg adc2_valid_pulse, adc2_ready, adc2_fault, frstdata_ok, cfg_ok,
    output reg [7:0] id_reg, range_rb, bw_rb, os_rb
);
    assign ad7606_os = 3'b111;
    assign ad7606_stby_n = 1'b1;
    reg [15:0] db_out;
    reg db_oe;
    assign ad7606_db = db_oe ? db_out : 16'hZZZZ;

    (* ASYNC_REG="TRUE" *) reg [1:0] busy_sync_ff;
    reg busy_prev;
    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            busy_sync_ff <= 0;
            busy_prev <= 0;
        end else begin
            busy_sync_ff <= {busy_sync_ff[0], ad7606_busy};
            busy_prev <= busy_sync_ff[1];
        end
    end
    wire busy_rise = busy_sync_ff[1] && !busy_prev;
    wire busy_fall = !busy_sync_ff[1] && busy_prev;

    // AD7606C-18 Rev B, Table 3 note 3. Cold start needs >2 s in total.
    localparam [26:0] POWER_CYCLES = SIM_FAST ? 16 : 105_000_000,
                      RESET_CYCLES = SIM_FAST ? 10 : 500,
                      RECOVERY_CYCLES = SIM_FAST ? 20 : 25_000,
                      EXIT_CYCLES = SIM_FAST ? 8 : 1000,
                      WATCHDOG_CYCLES = 100; // 2 us vs 650 ns max without OS
    localparam [4:0] POWER_WAIT=0, FULL_RESET=1, COMMAND=2, WR_SETUP=3,
                     WR_LOW=4, WR_HOLD=5, TURNAROUND=6, REG_SETUP=7,
                     REG_READ=8, REG_GAP=9, PERIOD_WAIT=10, BUSY_RISE=11,
                     BUSY_FALL=12, DATA_SETUP=13, DATA_FIRST=14, DATA_GAP=15,
                     DATA_SECOND=16, DATA_HOLD=17, REG_HOLD=18;
    reg [4:0] state;
    reg [26:0] remaining;
    reg [2:0] command_index;
    reg [15:0] frame;
    always @* begin
        case (command_index)
            0: frame = {1'b1, 7'h2F, 8'h00};
            1: frame = {1'b0, 7'h03, 8'h44};
            2: frame = {1'b0, 7'h07, 8'h03};
            3: frame = {1'b0, 7'h08, 8'h00};
            4: frame = {1'b1, 7'h03, 8'h00};
            5: frame = {1'b1, 7'h07, 8'h00};
            6: frame = {1'b1, 7'h08, 8'h00};
            default: frame = 16'h0000; // leave register mode
        endcase
    end

    reg header_error;
    wire config_matches = !header_error && id_reg[7:4] == 4'h3 && range_rb == 8'h44 &&
                          bw_rb == 8'h03 && os_rb == 8'h00;
    reg [5:0] cycle_age;
    reg [2:0] convst_pulse;
    assign ad7606_convst = convst_pulse[0];
    reg [15:0] word1;
    reg [15:14] word2; // DB17_DB1 and DB16_DB0 carry CH1[1:0] on pulse 2
    reg frst1, frst2, second_pair, got_third;

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            state <= POWER_WAIT;
            remaining <= POWER_CYCLES - 1'b1;
            command_index <= 0;
            ad7606_cs_n <= 1;
            ad7606_rd_n <= 1;
            ad7606_wr_n <= 1;
            ad7606_reset <= 0;
            db_oe <= 0;
            db_out <= 0;
            convst_pulse <= 0;
            cycle_age <= 0;
            word1 <= 0;
            word2 <= 0;
            frst1 <= 0;
            frst2 <= 0;
            ch1_raw18 <= 0;
            ch2_raw18 <= 0;
            second_pair <= 0; got_third <= 0;
            ch2_fault <= 0;
            ch2_valid <= 0;
            adc2_valid_pulse <= 0;
            adc2_ready <= 0;
            adc2_fault <= 0;
            frstdata_ok <= 0;
            cfg_ok <= 0;
            header_error <= 0;
            id_reg <= 0;
            range_rb <= 0;
            bw_rb <= 0;
            os_rb <= 0;
        end else begin
            adc2_valid_pulse <= 0;
            ch2_valid <= 0;
            if (!read_ch2) ch2_fault <= 0;
            convst_pulse <= {1'b0, convst_pulse[2:1]};
            if (cycle_age < 49) cycle_age <= cycle_age + 1'b1;
            if (remaining != 0) remaining <= remaining - 1'b1;
            case (state)
                POWER_WAIT: if (remaining == 0) begin
                    ad7606_reset <= 1;
                    remaining <= RESET_CYCLES - 1'b1;
                    state <= FULL_RESET;
                end
                FULL_RESET: if (remaining == 0) begin
                    ad7606_reset <= 0;
                    remaining <= RECOVERY_CYCLES - 1'b1;
                    state <= COMMAND;
                end
                COMMAND: if (remaining == 0) begin
                    ad7606_cs_n <= 0;
                    db_out <= frame;
                    db_oe <= 1;
                    state <= WR_SETUP;
                end
                WR_SETUP: begin
                    ad7606_wr_n <= 0;
                    remaining <= 2;
                    state <= WR_LOW;
                end
                WR_LOW: if (remaining == 0) begin
                    ad7606_wr_n <= 1;
                    remaining <= 1;
                    state <= WR_HOLD;
                end
                WR_HOLD: if (remaining == 0) begin
                    ad7606_cs_n <= 1;
                    db_oe <= 0;
                    if (command_index == 7) begin
                        remaining <= EXIT_CYCLES - 1'b1;
                        state <= PERIOD_WAIT;
                    end else begin
                        remaining <= 3; // WR rising edges >=220 ns apart (min 180 ns)
                        state <= TURNAROUND;
                    end
                end
                TURNAROUND: if (remaining == 0) begin
                    if (frame[15]) begin
                        ad7606_cs_n <= 0;
                        state <= REG_SETUP;
                    end else begin
                        command_index <= command_index + 1'b1;
                        state <= COMMAND;
                    end
                end
                REG_SETUP: begin
                    ad7606_rd_n <= 0;
                    remaining <= 3;
                    state <= REG_READ;
                end
                REG_READ: if (remaining == 0) begin
                    if (ad7606_db[15:8] != {1'b0, frame[14:8]}) header_error <= 1;
                    case (command_index)
                        0: id_reg <= ad7606_db[7:0];
                        4: range_rb <= ad7606_db[7:0];
                        5: bw_rb <= ad7606_db[7:0];
                        6: os_rb <= ad7606_db[7:0];
                    endcase
                    ad7606_rd_n <= 1;
                    state <= REG_HOLD;
                end
                REG_HOLD: begin
                    ad7606_cs_n <= 1;
                    remaining <= 3; // allow the ADC to release DB before driving it
                    state <= REG_GAP;
                end
                REG_GAP: if (remaining == 0) begin
                    if (command_index == 6) begin
                        cfg_ok <= config_matches;
                        adc2_fault <= !config_matches;
                    end
                    command_index <= command_index + 1'b1;
                    state <= COMMAND;
                end
                PERIOD_WAIT: if (cfg_ok && remaining == 0 && cycle_age == 49 && busy_sync_ff[1]) begin
                    adc2_fault <= 1;
                    adc2_ready <= 0;
                    frstdata_ok <= 0;
                end else if (cfg_ok && remaining == 0 && cycle_age == 49) begin
                    cycle_age <= 0;
                    convst_pulse <= 3'b111;
                    remaining <= WATCHDOG_CYCLES - 1'b1;
                    state <= BUSY_RISE;
                end
                // Watch even during CONVST. A stale high after a timeout
                // cannot stand in for a new conversion's rising edge.
                BUSY_RISE: if (busy_rise) begin
                    remaining <= WATCHDOG_CYCLES - 1'b1;
                    state <= BUSY_FALL;
                end else if (remaining == 0) begin
                    adc2_fault <= 1;
                    adc2_ready <= 0;
                    frstdata_ok <= 0;
                    state <= PERIOD_WAIT;
                end
                BUSY_FALL: if (busy_fall) begin
                    ad7606_cs_n <= 0;
                    second_pair <= 0; got_third <= 0;
                    state <= DATA_SETUP;
                end else if (remaining == 0) begin
                    adc2_fault <= 1;
                    adc2_ready <= 0;
                    frstdata_ok <= 0;
                    state <= PERIOD_WAIT;
                end
                // FRSTDATA is timed like DB, valid <=30 ns after RD falls.
                // Sample both together at 80 ns, before releasing RD.
                DATA_SETUP: begin
                    ad7606_rd_n <= 0;
                    remaining <= 3;
                    state <= DATA_FIRST;
                end
                DATA_FIRST: if (remaining == 0) begin
                    word1 <= ad7606_db;
                    got_third <= second_pair;
                    frst1 <= ad7606_frstdata;
                    ad7606_rd_n <= 1;
                    remaining <= 1;
                    state <= DATA_GAP;
                end
                DATA_GAP: if (remaining == 0) begin
                    ad7606_rd_n <= 0;
                    remaining <= 3;
                    state <= second_pair && !got_third ? DATA_FIRST : DATA_SECOND;
                end
                DATA_SECOND: if (remaining == 0) begin
                    word2 <= ad7606_db[15:14];
                    frst2 <= ad7606_frstdata;
                    ad7606_rd_n <= 1;
                    state <= DATA_HOLD;
                end
                DATA_HOLD: begin
                    ad7606_cs_n <= 1;
                    state <= PERIOD_WAIT;
                    if (second_pair) begin
                        // FRSTDATA must remain low for both words of channel 2.
                        ch2_fault <= frst1 || frst2;
                        if (read_ch2 && !frst1 && !frst2) begin
                            ch2_raw18 <= $signed({word1, word2[15:14]});
                            ch2_valid <= 1;
                        end
                    end else begin
                        frstdata_ok <= frst1 && !frst2;
                        if (cfg_ok && frst1 && !frst2) begin
                            ch1_raw18 <= $signed({word1, word2[15:14]});
                            adc2_ready <= 1;
                            adc2_valid_pulse <= 1;
                            adc2_fault <= 0;
                            if (read_ch2) begin
                                // Reuse word capture FSM. Keep CS asserted. RD high for two cycles.
                                ad7606_cs_n <= 0;
                                second_pair <= 1;
                                remaining <= 0;
                                state <= DATA_GAP;
                            end
                        end else begin
                            adc2_fault <= 1;
                            adc2_ready <= 0;
                        end
                    end
                end
            endcase
        end
    end
endmodule
