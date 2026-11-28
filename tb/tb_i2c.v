`timescale 1ns / 1ps
//==============================================================================
// Модуль    : tb_i2c
// Опис      : Тестбенч для функціональної верифікації I2C master + slave.
//             - генерує CLK 100 МГц і RESET;
//             - моделює шину I2C з підтягувальними резисторами (pullup);
//             - тест 1, 2: запис байтів у slave (перевірка Tx майстра і Rx slave);
//             - тест 3: читання байта зі slave (імітація передачі від іншого
//               пристрою, перевірка Rx майстра);
//             - тест 4: звернення за неіснуючою адресою (очікується NACK).
// Автор     : Левкулич Арсен Михайлович, КІ-405, варіант 14 (I2C, Verilog)
//==============================================================================
module tb_i2c;

    localparam [6:0] SLAVE_ADDR = 7'h50;

    // Тактовий сигнал і скидання
    reg clk = 1'b0;
    reg rst = 1'b1;
    always #5 clk = ~clk;            // період 10 нс -> 100 МГц

    // Шина I2C: відкритий стік + підтягування до 1
    wire sda, scl;
    pullup (sda);
    pullup (scl);

    // Сигнали керування майстром
    reg        start   = 1'b0;
    reg        rw      = 1'b0;
    reg  [6:0] addr    = 7'd0;
    reg  [7:0] data_in = 8'd0;
    wire [7:0] data_out;
    wire       busy, done, ack_error;

    // Сигнали slave
    reg  [7:0] slave_tx = 8'h00;
    wire [7:0] slave_rx;
    wire       slave_rx_valid, slave_addr_match;

    integer errors = 0;

    // Пристрій, що тестується: master
    i2c_master #(
        .CLK_FREQ(100_000_000),
        .I2C_FREQ(100_000)
    ) dut_master (
        .clk(clk), .rst(rst), .start(start), .rw(rw), .addr(addr),
        .data_in(data_in), .data_out(data_out), .busy(busy), .done(done),
        .ack_error(ack_error), .sda(sda), .scl(scl)
    );

    // Пристрій, що тестується: slave
    i2c_slave #(
        .SLAVE_ADDR(SLAVE_ADDR)
    ) dut_slave (
        .clk(clk), .rst(rst), .scl(scl), .sda(sda),
        .tx_data(slave_tx), .rx_data(slave_rx),
        .rx_valid(slave_rx_valid), .addr_match(slave_addr_match)
    );

    // Запуск однієї транзакції та очікування її завершення
    task i2c_transfer(input [6:0] a, input r, input [7:0] d);
        begin
            @(posedge clk);
            addr <= a; rw <= r; data_in <= d; start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;
            @(posedge done);
            @(posedge clk);
        end
    endtask

    // Перевірка результату
    task check_result(input cond, input [8*40-1:0] name);
        begin
            if (cond) $display("[%t] PASS: %0s", $time, name);
            else begin
                $display("[%t] FAIL: %0s", $time, name);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        $timeformat(-6, 2, " us", 10);   // час у мікросекундах
        $display("=== I2C testbench start ===");
        repeat (20) @(posedge clk);
        rst = 1'b0;
        repeat (100) @(posedge clk);

        // Тест 1: запис 0xA5 за адресою 0x50
        i2c_transfer(SLAVE_ADDR, 1'b0, 8'hA5);
        $display("Test 1: write 0xA5 -> slave_rx = 0x%h, ack_error = %b", slave_rx, ack_error);
        check_result(!ack_error && slave_rx == 8'hA5, "Test 1 write 0xA5");
        repeat (500) @(posedge clk);

        // Тест 2: запис 0x3C за адресою 0x50
        i2c_transfer(SLAVE_ADDR, 1'b0, 8'h3C);
        $display("Test 2: write 0x3C -> slave_rx = 0x%h, ack_error = %b", slave_rx, ack_error);
        check_result(!ack_error && slave_rx == 8'h3C, "Test 2 write 0x3C");
        repeat (500) @(posedge clk);

        // Тест 3: читання зі slave (slave віддає 0xC3)
        slave_tx = 8'hC3;
        i2c_transfer(SLAVE_ADDR, 1'b1, 8'h00);
        $display("Test 3: read -> data_out = 0x%h, ack_error = %b", data_out, ack_error);
        check_result(!ack_error && data_out == 8'hC3, "Test 3 read 0xC3");
        repeat (500) @(posedge clk);

        // Тест 4: неіснуюча адреса 0x21 - очікуємо NACK
        i2c_transfer(7'h21, 1'b0, 8'hFF);
        $display("Test 4: wrong address 0x21 -> ack_error = %b", ack_error);
        check_result(ack_error == 1'b1, "Test 4 NACK on wrong address");
        repeat (500) @(posedge clk);

        if (errors == 0) $display("=== ALL TESTS PASSED ===");
        else             $display("=== TESTS FAILED: %0d ===", errors);
        $finish;
    end

    // Запис осцилограм у файл VCD (для GTKWave)
    initial begin
        $dumpfile("tb_i2c.vcd");
        $dumpvars(0, tb_i2c);
    end

    // Захист від зависання
    initial begin
        #5_000_000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
