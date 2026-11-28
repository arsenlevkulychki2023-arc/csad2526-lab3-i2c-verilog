`timescale 1ns / 1ps
//==============================================================================
// Модуль    : i2c_slave
// Опис      : Slave-пристрій шини I2C (приймач Rx + передавач відповіді).
//             Працює з передискретизацією: лінії SCL і SDA синхронізуються
//             системним тактом clk, після чого виявляються фронти SCL та
//             умови START (SDA 1->0 при SCL = 1) і STOP (SDA 0->1 при SCL = 1).
//             Дані зчитуються по фронту SCL, змінюються по спаду SCL.
// Автор     : Левкулич Арсен Михайлович, КІ-405, варіант 14 (I2C, Verilog)
//==============================================================================
module i2c_slave #(
    parameter [6:0] SLAVE_ADDR = 7'h50     // власна адреса пристрою
)(
    input  wire       clk,         // системний тактовий сигнал (>> f SCL)
    input  wire       rst,         // синхронне скидання, активний рівень 1
    input  wire       scl,         // лінія тактування I2C (тільки вхід)
    inout  wire       sda,         // лінія даних I2C (open-drain)
    input  wire [7:0] tx_data,     // байт, що віддається майстру при читанні
    output reg  [7:0] rx_data,     // останній прийнятий від майстра байт
    output reg        rx_valid,    // імпульс 1 такт - прийнято новий байт
    output reg        addr_match   // 1 - пристрій адресовано в поточній транзакції
);

    // Стани FSM приймача
    localparam [2:0] S_IDLE     = 3'd0,  // очікування START
                     S_ADDR     = 3'd1,  // прийом адреси + R/W
                     S_ADDR_ACK = 3'd2,  // видача ACK на адресу
                     S_RX       = 3'd3,  // прийом байта даних
                     S_RX_ACK   = 3'd4,  // видача ACK на дані
                     S_TX       = 3'd5,  // передача байта майстру
                     S_TX_ACK   = 3'd6;  // прийом ACK/NACK від майстра

    reg [2:0] state;
    reg [2:0] scl_sync, sda_sync;  // синхронізатори + історія для виявлення фронтів
    reg [3:0] bit_cnt;             // кількість прийнятих/переданих біт (0..8)
    reg [7:0] shreg;               // зсувний регістр прийому
    reg [7:0] txsh;                // зсувний регістр передачі
    reg       rw;                  // біт напрямку з адресного байта
    reg       master_ack;          // 1 - майстер підтвердив прийнятий байт
    reg       sda_low;             // 1 - тягнути SDA у 0

    assign sda = sda_low ? 1'b0 : 1'bz;

    // Виявлення подій на шині (за синхронізованими значеннями)
    wire scl_rise  = ~scl_sync[2] &  scl_sync[1];
    wire scl_fall  =  scl_sync[2] & ~scl_sync[1];
    wire sda_rise  = ~sda_sync[2] &  sda_sync[1];
    wire sda_fall  =  sda_sync[2] & ~sda_sync[1];
    wire scl_high  =  scl_sync[1];
    wire sda_bit   =  sda_sync[1];
    wire start_det =  sda_fall & scl_high;   // умова START
    wire stop_det  =  sda_rise & scl_high;   // умова STOP

    always @(posedge clk) begin
        if (rst) begin
            state      <= S_IDLE;
            scl_sync   <= 3'b111;
            sda_sync   <= 3'b111;
            bit_cnt    <= 4'd0;
            shreg      <= 8'd0;
            txsh       <= 8'd0;
            rw         <= 1'b0;
            master_ack <= 1'b0;
            sda_low    <= 1'b0;
            rx_data    <= 8'd0;
            rx_valid   <= 1'b0;
            addr_match <= 1'b0;
        end else begin
            scl_sync <= {scl_sync[1:0], scl};
            sda_sync <= {sda_sync[1:0], sda};
            rx_valid <= 1'b0;

            if (start_det) begin                 // START (або повторний START)
                state      <= S_ADDR;
                bit_cnt    <= 4'd0;
                sda_low    <= 1'b0;
                addr_match <= 1'b0;
            end else if (stop_det) begin         // STOP - кінець транзакції
                state      <= S_IDLE;
                sda_low    <= 1'b0;
                addr_match <= 1'b0;
            end else begin
                case (state)
                    S_ADDR: begin
                        if (scl_rise) begin
                            shreg   <= {shreg[6:0], sda_bit};
                            bit_cnt <= bit_cnt + 1'b1;
                        end else if (scl_fall && bit_cnt == 4'd8) begin
                            if (shreg[7:1] == SLAVE_ADDR) begin   // адреса наша
                                state      <= S_ADDR_ACK;
                                sda_low    <= 1'b1;               // ACK
                                rw         <= shreg[0];
                                addr_match <= 1'b1;
                            end else
                                state <= S_IDLE;                  // чужа адреса - мовчимо
                        end
                    end
                    S_ADDR_ACK: if (scl_fall) begin
                        if (rw) begin                             // читання: віддаємо tx_data
                            state   <= S_TX;
                            sda_low <= ~tx_data[7];
                            txsh    <= {tx_data[6:0], 1'b0};
                            bit_cnt <= 4'd1;
                        end else begin                            // запис: приймаємо байт
                            state   <= S_RX;
                            sda_low <= 1'b0;
                            bit_cnt <= 4'd0;
                        end
                    end
                    S_RX: begin
                        if (scl_rise) begin
                            shreg   <= {shreg[6:0], sda_bit};
                            bit_cnt <= bit_cnt + 1'b1;
                        end else if (scl_fall && bit_cnt == 4'd8) begin
                            rx_data  <= shreg;                    // байт прийнято
                            rx_valid <= 1'b1;
                            sda_low  <= 1'b1;                     // ACK
                            state    <= S_RX_ACK;
                        end
                    end
                    S_RX_ACK: if (scl_fall) begin
                        sda_low <= 1'b0;
                        bit_cnt <= 4'd0;
                        state   <= S_RX;                          // готові до наступного байта
                    end
                    S_TX: if (scl_fall) begin
                        if (bit_cnt == 4'd8) begin
                            sda_low <= 1'b0;                      // відпускаємо SDA для ACK майстра
                            state   <= S_TX_ACK;
                        end else begin
                            sda_low <= ~txsh[7];
                            txsh    <= {txsh[6:0], 1'b0};
                            bit_cnt <= bit_cnt + 1'b1;
                        end
                    end
                    S_TX_ACK: begin
                        if (scl_rise)
                            master_ack <= ~sda_bit;               // 0 на SDA = ACK
                        else if (scl_fall) begin
                            if (master_ack) begin                 // ACK - наступний байт
                                state   <= S_TX;
                                sda_low <= ~tx_data[7];
                                txsh    <= {tx_data[6:0], 1'b0};
                                bit_cnt <= 4'd1;
                            end else
                                state <= S_IDLE;                  // NACK - чекаємо STOP
                        end
                    end
                    default: ;                                    // S_IDLE
                endcase
            end
        end
    end

endmodule
