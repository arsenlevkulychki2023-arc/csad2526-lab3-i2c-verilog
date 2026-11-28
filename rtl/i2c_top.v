`timescale 1ns / 1ps
//==============================================================================
// Модуль    : i2c_top
// Опис      : Верхній рівень для синтезу. Містить master і slave I2C з
//             окремими зовнішніми лініями (на платі їх з'єднують провідниками
//             з підтягувальними резисторами 4,7 кОм до 3,3 В).
// Автор     : Левкулич Арсен Михайлович, КІ-405, варіант 14 (I2C, Verilog)
//==============================================================================
module i2c_top (
    input  wire       clk,          // 100 МГц
    input  wire       rst,
    // інтерфейс керування майстром
    input  wire       start,
    input  wire       rw,
    input  wire [6:0] addr,
    input  wire [7:0] data_in,
    output wire [7:0] data_out,
    output wire       busy,
    output wire       done,
    output wire       ack_error,
    inout  wire       m_sda,        // SDA майстра
    inout  wire       m_scl,        // SCL майстра
    // інтерфейс slave-пристрою
    input  wire       s_scl,        // SCL на вході slave
    inout  wire       s_sda,        // SDA slave
    input  wire [7:0] s_tx_data,
    output wire [7:0] s_rx_data,
    output wire       s_rx_valid,
    output wire       s_addr_match
);

    i2c_master #(
        .CLK_FREQ(100_000_000),
        .I2C_FREQ(100_000)
    ) u_master (
        .clk(clk), .rst(rst), .start(start), .rw(rw), .addr(addr),
        .data_in(data_in), .data_out(data_out), .busy(busy), .done(done),
        .ack_error(ack_error), .sda(m_sda), .scl(m_scl)
    );

    i2c_slave #(
        .SLAVE_ADDR(7'h50)
    ) u_slave (
        .clk(clk), .rst(rst), .scl(s_scl), .sda(s_sda),
        .tx_data(s_tx_data), .rx_data(s_rx_data),
        .rx_valid(s_rx_valid), .addr_match(s_addr_match)
    );

endmodule
