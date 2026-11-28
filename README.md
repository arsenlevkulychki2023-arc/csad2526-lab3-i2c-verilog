# Лабораторна робота №3 — I2C на Verilog (варіант 14)

Виконав: Левкулич Арсен Михайлович, КІ-405

## Структура

| Файл | Призначення |
|---|---|
| `rtl/i2c_master.v` | Master I2C: генерація SCL, START/STOP, передача адреси та даних (Tx), читання байта (Rx) |
| `rtl/i2c_slave.v` | Slave I2C (адреса 0x50): прийом байтів (Rx), відповідь на читання |
| `rtl/i2c_top.v` | Верхній рівень для синтезу (master + slave) |
| `tb/tb_i2c.v` | Тестбенч: запис 0xA5, 0x3C, читання 0xC3, NACK на чужу адресу |
| `constr/i2c.sdc` | Обмеження для Quartus: такт 100 МГц |
| `constr/i2c.xdc` | Обмеження для Vivado: такт 100 МГц |

## Параметри

- Системний такт: 100 МГц
- Частота SCL: 100 кГц (Standard mode)
- Цільова ПЛІС: Intel/Altera Cyclone IV E `EP4CE6E22C8`
- Синтез і часовий аналіз: Quartus Prime Lite 25.1
- Симуляція: Icarus Verilog + GTKWave

## Симуляція

```
iverilog -o tb_i2c.vvp tb/tb_i2c.v rtl/i2c_master.v rtl/i2c_slave.v
vvp tb_i2c.vvp
gtkwave tb_i2c.vcd
```
