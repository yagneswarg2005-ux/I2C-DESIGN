IVERILOG ?= iverilog
VVP ?= vvp

.PHONY: test clean
test:
	mkdir -p build
	$(IVERILOG) -g2012 -Wall -s tb_i2c_master -o build/i2c_master.vvp rtl/i2c_master.v simulations/testbenches/tb_i2c_master.sv
	$(VVP) build/i2c_master.vvp

clean:
	rm -f build/i2c_master.vvp build/i2c_master.vcd
