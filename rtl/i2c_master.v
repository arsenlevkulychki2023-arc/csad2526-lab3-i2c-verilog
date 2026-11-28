`timescale 1ns / 1ps
//==============================================================================
// Модуль    : i2c_master
// Опис      : Master-пристрій шини I2C (передавач Tx + приймач Rx майстра).
//             Генерує тактовий сигнал SCL, умови START/STOP, передає
//             7-бітну адресу + біт R/W, після чого записує (Write) або
//             читає (Read) один байт даних. Лінії SDA/SCL - відкритий стік
//             (open-drain): модуль або тягне лінію в 0, або відпускає (Z),
//             логічна 1 забезпечується зовнішнім підтягувальним резистором.
// Автор     : Левкулич Арсен Михайлович, КІ-405, варіант 14 (I2C, Verilog)
//==============================================================================
module i2c_master #(
    parameter integer CLK_FREQ = 100_000_000, // частота системного такту, Гц
    parameter integer I2C_FREQ = 100_000      // частота SCL, Гц (100 кГц - Standard mode)
)(
    input  wire       clk,        // системний тактовий сигнал
    input  wire       rst,        // синхронне скидання, активний рівень 1
    input  wire       start,      // імпульс запуску транзакції (1 такт)
    input  wire       rw,         // напрямок: 0 - запис у slave, 1 - читання зі slave
    input  wire [6:0] addr,       // 7-бітна адреса slave-пристрою
    input  wire [7:0] data_in,    // байт для запису (rw = 0)
    output reg  [7:0] data_out,   // прийнятий байт (rw = 1)
    output reg        busy,       // 1 - триває транзакція
    output reg        done,       // імпульс 1 такт - транзакцію завершено
    output reg        ack_error,  // 1 - slave не підтвердив (NACK)
    inout  wire       sda,        // лінія даних I2C (open-drain)
    inout  wire       scl         // лінія тактування I2C (open-drain)
);

    //--------------------------------------------------------------------------
    // Дільник частоти. Кожен біт I2C ділиться на 4 чверті (фази 0..3):
    //   фаза 0: SCL = 0, виставляємо біт на SDA
    //   фаза 1: SCL = 1 (у кінці фази - зчитування SDA)
    //   фаза 2: SCL = 1
    //   фаза 3: SCL = 0
    //--------------------------------------------------------------------------
    localparam integer QUARTER = CLK_FREQ / (4 * I2C_FREQ); // тактів clk на чверть біта
    localparam integer CW      = (QUARTER > 1) ? $clog2(QUARTER) : 1;

    // Кодування станів скінченного автомата (FSM)
    localparam [3:0] S_IDLE      = 4'd0,  // шина вільна, очікування start
                     S_START     = 4'd1,  // формування умови START
                     S_ADDR      = 4'd2,  // передача 7 біт адреси + R/W
                     S_ADDR_ACK  = 4'd3,  // прийом ACK на адресу
                     S_WRITE     = 4'd4,  // передача байта даних
                     S_WRITE_ACK = 4'd5,  // прийом ACK на дані
                     S_READ      = 4'd6,  // прийом байта даних
                     S_READ_ACK  = 4'd7,  // передача NACK (останній байт)
                     S_STOP      = 4'd8;  // формування умови STOP

    reg [3:0]    state;         // поточний стан FSM
    reg [1:0]    phase;         // чверть поточного біта
    reg [CW-1:0] cnt;           // лічильник дільника частоти
    reg [2:0]    bit_cnt;       // номер біта в байті (7..0)
    reg [7:0]    tx_shift;      // зсувний регістр передавача (MSB першим)
    reg [7:0]    rx_shift;      // зсувний регістр приймача
    reg          rw_latched;    // зафіксований напрямок транзакції
    reg [7:0]    data_latched;  // зафіксований байт для запису
    reg          ack_bit;       // прочитаний біт підтвердження (0 = ACK)
    reg          scl_low;       // 1 - тягнути SCL у 0 (регістровий вихід)
    reg          sda_low;       // 1 - тягнути SDA у 0 (регістровий вихід)
    reg          scl_low_n;     // наступне значення scl_low (комбінаційне)
    reg          sda_low_n;     // наступне значення sda_low (комбінаційне)
    reg [1:0]    sda_sync;      // 2-тригерний синхронізатор вхідного SDA

    wire tick   = (cnt == QUARTER - 1);  // кінець чверті біта
    wire sda_in = sda_sync[1];           // синхронізоване значення SDA

    // Open-drain виходи: 0 або високоімпедансний стан
    assign scl = scl_low ? 1'b0 : 1'bz;
    assign sda = sda_low ? 1'b0 : 1'bz;

    //--------------------------------------------------------------------------
    // Комбінаційна логіка виходів: рівні SCL/SDA для поточного стану і фази
    //--------------------------------------------------------------------------
    always @* begin
        scl_low_n = 1'b0;  // за замовчуванням лінії відпущені (1)
        sda_low_n = 1'b0;
        case (state)
            S_START: begin       // SDA падає при SCL = 1
                scl_low_n = (phase == 2'd3);
                sda_low_n = (phase >= 2'd2);
            end
            S_ADDR, S_WRITE: begin  // біт даних, MSB першим
                scl_low_n = (phase == 2'd0) || (phase == 2'd3);
                sda_low_n = ~tx_shift[7];
            end
            S_ADDR_ACK, S_WRITE_ACK, S_READ, S_READ_ACK: begin
                // SDA відпущена: керує slave (ACK / дані) або майстер дає NACK
                scl_low_n = (phase == 2'd0) || (phase == 2'd3);
                sda_low_n = 1'b0;
            end
            S_STOP: begin        // SDA росте при SCL = 1
                scl_low_n = (phase == 2'd0);
                sda_low_n = (phase <= 2'd1);
            end
            default: ;           // S_IDLE: шина вільна
        endcase
    end

    //--------------------------------------------------------------------------
    // Послідовна логіка: дільник, фази, переходи FSM, зсувні регістри
    //--------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            state        <= S_IDLE;
            phase        <= 2'd0;
            cnt          <= {CW{1'b0}};
            bit_cnt      <= 3'd0;
            tx_shift     <= 8'd0;
            rx_shift     <= 8'd0;
            rw_latched   <= 1'b0;
            data_latched <= 8'd0;
            ack_bit      <= 1'b1;
            data_out     <= 8'd0;
            busy         <= 1'b0;
            done         <= 1'b0;
            ack_error    <= 1'b0;
            scl_low      <= 1'b0;
            sda_low      <= 1'b0;
            sda_sync     <= 2'b11;
        end else begin
            scl_low  <= scl_low_n;
            sda_low  <= sda_low_n;
            sda_sync <= {sda_sync[0], sda};
            done     <= 1'b0;

            if (state == S_IDLE) begin
                cnt   <= {CW{1'b0}};
                phase <= 2'd0;
                if (start) begin               // фіксуємо параметри транзакції
                    state        <= S_START;
                    busy         <= 1'b1;
                    ack_error    <= 1'b0;
                    tx_shift     <= {addr, rw};
                    rw_latched   <= rw;
                    data_latched <= data_in;
                end
            end else if (!tick) begin
                cnt <= cnt + 1'b1;
            end else begin
                cnt   <= {CW{1'b0}};
                phase <= phase + 1'b1;

                // Кінець фази 1: SCL стабільно високий - зчитуємо SDA
                if (phase == 2'd1) begin
                    case (state)
                        S_ADDR_ACK, S_WRITE_ACK: ack_bit  <= sda_in;
                        S_READ:                  rx_shift <= {rx_shift[6:0], sda_in};
                        default: ;
                    endcase
                end

                // Кінець фази 3: біт завершено - перехід до наступного
                if (phase == 2'd3) begin
                    case (state)
                        S_START: begin
                            state   <= S_ADDR;
                            bit_cnt <= 3'd7;
                        end
                        S_ADDR: begin
                            if (bit_cnt == 3'd0) state <= S_ADDR_ACK;
                            else begin
                                bit_cnt  <= bit_cnt - 1'b1;
                                tx_shift <= {tx_shift[6:0], 1'b0};
                            end
                        end
                        S_ADDR_ACK: begin
                            if (ack_bit) begin           // NACK - slave відсутній
                                ack_error <= 1'b1;
                                state     <= S_STOP;
                            end else if (rw_latched) begin
                                state   <= S_READ;
                                bit_cnt <= 3'd7;
                            end else begin
                                state    <= S_WRITE;
                                tx_shift <= data_latched;
                                bit_cnt  <= 3'd7;
                            end
                        end
                        S_WRITE: begin
                            if (bit_cnt == 3'd0) state <= S_WRITE_ACK;
                            else begin
                                bit_cnt  <= bit_cnt - 1'b1;
                                tx_shift <= {tx_shift[6:0], 1'b0};
                            end
                        end
                        S_WRITE_ACK: begin
                            if (ack_bit) ack_error <= 1'b1;
                            state <= S_STOP;
                        end
                        S_READ: begin
                            if (bit_cnt == 3'd0) state <= S_READ_ACK;
                            else bit_cnt <= bit_cnt - 1'b1;
                        end
                        S_READ_ACK: begin
                            data_out <= rx_shift;
                            state    <= S_STOP;
                        end
                        S_STOP: begin
                            state <= S_IDLE;
                            busy  <= 1'b0;
                            done  <= 1'b1;
                        end
                        default: state <= S_IDLE;
                    endcase
                end
            end
        end
    end

endmodule
