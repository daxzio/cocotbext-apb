TOPLEVEL_LANG?=verilog
TOPLEVEL?=dut
COCOTB_TEST_MODULES?=test_dut

ifeq ($(TOPLEVEL_LANG),verilog)
    WAVES=1
endif
# COCOTB_RESOLVE_X?=ZEROS
# export COCOTB_RESOLVE_X

ifneq (,$(wildcard ./makefile_synth.mak))
default: vivado_build
SIM?=icarus
else
default: sim
ifeq ($(SIM),icarus)
sim: clean_sim_build
.PHONY: clean_sim_build
clean_sim_build:
	rm -rf sim_build
endif
endif

# Build source lists before including Makefile.sim. Makefile.xezim snapshots
# VERILOG_SOURCES with `:=` at include time; a later += is invisible and the
# run is skipped as "no sources".
VERILOG_DESIGN?=\
    ${SIM_VERILOG_SOURCES} \
    ${XILINX_SIM_SOURCES} \
    ${EXT_VERILOG_SOURCES} \
    ${INT_VERILOG_SOURCES}

VERILOG_SOURCES+=\
    ${VERILOG_DESIGN} \
    ${COCOTB_SOURCES}

# A blank += still defines VHDL_SOURCES. Icarus rejects the run when that
# variable is set at all, including whitespace.
ifneq ($(strip $(INT_VHDL_SOURCES)$(EXT_VHDL_SOURCES)),)
VHDL_SOURCES += $(INT_VHDL_SOURCES) $(EXT_VHDL_SOURCES)
endif

# simulators/Makefile.xezim resolves the simulator with find_command(), which
# only exists in newer cocotb Makefile.inc files. On cocotb 2.0.x the call
# expands to nothing, CMD is left empty, and the run dies with
# "bash: --sv2017: command not found". Define it only when the installed
# cocotb does not provide one. Must precede the Makefile.sim include because
# Makefile.xezim expands CMD with := at include time.
ifeq ($(origin find_command),undefined)
define find_command
    $(or $(shell :; command -v $(1) 2>/dev/null),$(error Unable to locate command '$(1)'))
endef
endif

ifneq ($(filter $(SIM),xsim vivado),)
# XSim has no VPI/VHPI, so there is no cocotb simulators/Makefile.xsim to
# include. xsim_helper.mak defines `sim` from the variables already resolved
# above and drives cocotb-vivado instead (`make sim SIM=xsim`).
include ${WORK_BASE}/rtlflo/xsim_helper.mak
else
include $(shell cocotb-config --makefiles)/Makefile.sim
endif
include ${WORK_BASE}/rtlflo/xilinx_helper.mak
include ${WORK_BASE}/rtlflo/verible_helper.mak
include ${WORK_BASE}/rtlflo/git_helper.mak

# DEFINES += COCOTB_RUNNING=1
export COCOTB_RUNNING
ifeq ($(TOPLEVEL_LANG),verilog)
	ifeq ($(SIM), icarus)
        DEFINES += COCOTB_ICARUS=1
	else ifeq ($(SIM), ius)
        DEFINES += COCOTB_CADENCE=1
        DEFINES += COCOTB_IUS=1
		COMPILE_ARGS += -disable_sem2009
		COMPILE_ARGS += -sv
		COMPILE_ARGS += -top ${TOPLEVEL}
	else ifeq ($(SIM),xcelium)
        DEFINES += COCOTB_CADENCE=1
        DEFINES += COCOTB_XCELIUM=1
		COMPILE_ARGS += -disable_sem2009
		COMPILE_ARGS += -sv
		COMPILE_ARGS += -top ${TOPLEVEL}
	else ifeq ($(SIM),xezim)
        DEFINES += COCOTB_XEZIM=1
   	else ifeq ($(SIM),verilator)
        DEFINES += COCOTB_VERILATOR=1
		COMPILE_ARGS += --no-timing -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-STMTDLY
# 		COMPILE_ARGS += --public
# 		COMPILE_ARGS += --public-flat-rw
# 		COMPILE_ARGS += --public-depth 10 --hierarchical -j 8 --public-flat-rw
# 	    EXTRA_ARGS += --public-depth 10
# 		PLUSARGS += --public-depth 10
	endif
endif

ifeq ($(WAVES),1)
    DEFINES += COCOTB_WAVES=1
#     WAVES=1
	ifeq ($(SIM),verilator)
		COCOTB_PLUSARGS += --trace
		EXTRA_ARGS += --trace # vcd format
		EXTRA_ARGS += --trace-fst
		EXTRA_ARGS += --trace-structs
	endif
endif


# Process generics
ifeq ($(TOPLEVEL_LANG),verilog)
	ifeq ($(SIM), icarus)
	    COMPILE_ARGS += $(addprefix -P${TOPLEVEL}., $(GENERICS))
	else ifneq ($(filter $(SIM),questa modelsim riviera activehdl),)
	    SIM_ARGS += $(addprefix -g, $(GENERICS))
	else ifeq ($(SIM),vcs)
	    COMPILE_ARGS += $(addprefix -pvalue+/, $(GENERICS))
	else ifeq ($(SIM),verilator)
	    COMPILE_ARGS += $(addprefix -G, $(GENERICS))
	else ifneq ($(filter $(SIM),ius xcelium),)
	    EXTRA_ARGS += $(addprefix -defparam ${TOPLEVEL}., $(GENERICS))
	else ifeq ($(SIM),xezim)
	    # -g/<module>/NAME overrides that module only; instance values still win.
	    # Quote the same way as Icarus (-P) and Verilator (-G). GENERICS already
	    # stores PRELOAD_FILE="path"; a bare expansion lets the shell eat those
	    # quotes, and xezim then rejects the path on an untyped string parameter.
	    COMPILE_ARGS += $(addprefix -g/${TOPLEVEL}/, $(addsuffix ', $(subst =,=', $(GENERICS))))
   	endif
else ifeq ($(TOPLEVEL_LANG),vhdl)
    ifneq ($(filter $(SIM),ghdl questa modelsim riviera activehdl),)
        # ghdl, questa, and aldec all use SIM_ARGS with '-g' for setting generics
        SIM_ARGS += $(addprefix -g, $(GENERICS))
    else ifneq ($(filter $(SIM),ius xcelium),)
        SIM_ARGS += $(addprefix -generic \"${TOPLEVEL}:, $(addsuffix \", $(subst =,=>, $(GENERICS))))
    endif
else
    $(error "A valid value (verilog or vhdl) was not provided for TOPLEVEL_LANG=$(TOPLEVEL_LANG)")
endif

# Process defines
ifeq ($(TOPLEVEL_LANG),verilog)
	ifeq ($(SIM), icarus)
	    COMPILE_ARGS += $(addprefix -D , $(DEFINES))
	else ifneq ($(filter $(SIM),questa modelsim riviera activehdl),)
	    #SIM_ARGS += $(addprefix -g, $(GENERICS))
	else ifeq ($(SIM),vcs)
	    #COMPILE_ARGS += $(addprefix -pvalue+/, $(GENERICS))
	else ifeq ($(SIM),verilator)
	    EXTRA_ARGS += $(addprefix -D, $(DEFINES))
	else ifneq ($(filter $(SIM),ius xcelium),)
	    EXTRA_ARGS += $(addprefix -define , $(DEFINES))
	else ifeq ($(SIM),xezim)
	    COMPILE_ARGS += $(addprefix -D , $(DEFINES))
	endif
else ifeq ($(TOPLEVEL_LANG),vhdl)
    ifneq ($(filter $(SIM),ghdl questa modelsim riviera activehdl),)
        #SIM_ARGS += $(addprefix -g, $(GENERICS))
    else ifneq ($(filter $(SIM),ius xcelium),)
        #SIM_ARGS += $(addprefix -generic \"${TOPLEVEL}:, $(addsuffix \", $(subst =,=>, $(GENERICS))))
    endif
else
    $(error "A valid value (verilog or vhdl) was not provided for TOPLEVEL_LANG=$(TOPLEVEL_LANG)")
endif

${CDSLIB}:
	echo "include \$${INCISIVE_HOME}/tools.lnx86/inca/files/cds.lib" > ${CDSLIB}

cdslib:: ${CDSLIB}

all_libs_clean::
	@rm -rf ${CDSLIB}

waves:
ifeq ($(SIM), icarus)
	gtkwave sim_build/*.fst &
else ifeq ($(SIM), ius)
	simvision -waves waves.shm &
else ifeq ($(SIM),verilator)
	gtkwave dump.fst &
endif

clean::
	rm -rf __pycache__/ .simvision/ .Xil/ results.xml *.trn *.dsn vivado* *.vcd *.out irun* simvision* xrun* .bpad/ waves.shm/ *.err INCA_libs/ *.fst* ncvlog.log combined_results.xml
