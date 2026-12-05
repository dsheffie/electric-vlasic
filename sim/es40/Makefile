# Electric Vlasic ES40 SoC co-sim: rtl/es40/es40_soc.sv + rtl/common + the
# axpcore core, with axpcore's lockstep checker and ES40 board model.
#
#   make                       # build es40_tb against the axpcore submodule
#   make AXPCORE=~/code/axpcore  # ... against a live axpcore tree
#
# Derived from THIS Makefile's location (as Kodiak's sim), so a build in any
# checkout compiles that checkout's submodule.  The model is verilated with
# --prefix Vcore_l1d_l1i so axpcore's top.hh drives es40_soc unchanged.
MKFILE_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
AXPCORE ?= $(MKFILE_DIR)../../axpcore
RTL      = $(MKFILE_DIR)../../rtl
ARM      = $(MKFILE_DIR)../../arm

VERILATOR     ?= /home/dsheffie/local/bin/verilator
VERILATOR_INC  = /home/dsheffie/local/share/verilator/include
CXX            = clang++-14 -flto
SF_DIR         = $(AXPCORE)/softfloat/build/Linux-x86_64-GCC
SF_LIB         = $(SF_DIR)/softfloat.a
CXXFLAGS       = -std=c++14 -g -O3 -fomit-frame-pointer -I$(VERILATOR_INC) -I$(VERILATOR_INC)/vltstd \
                 -Iobj_dir -I$(AXPCORE)/sim -I$(AXPCORE)/board -I$(ARM)/common -I$(SF_DIR) -I$(AXPCORE)/softfloat/source/include
LIBS           = -lboost_program_options -lboost_serialization -lunwind -lpthread

# axpcore's checker, board model and helpers, built here from the core tree
CORE_CC  = loadelf interpret alpha_interp es40_board sym810 s3vga axfb vnc scsi_disk disassemble helper saveState syscall temu_code
CORE_OBJ = $(addprefix core_,$(addsuffix .o,$(CORE_CC)))
OBJ      = es40_tb.o verilated.o verilated_fst_c.o $(CORE_OBJ)

SV_SRC = lint.vlt $(wildcard $(RTL)/es40/*.sv) $(wildcard $(RTL)/common/*.sv) $(wildcard $(AXPCORE)/rtl/*.sv) $(wildcard $(AXPCORE)/rtl/*.vh)
VFLAGS ?=

EXE = es40_tb

.PHONY : all clean

all : $(EXE)

$(EXE) : $(OBJ) obj_dir/Vcore_l1d_l1i__ALL.a $(SF_LIB)
	$(CXX) $(CXXFLAGS) $(OBJ) obj_dir/*.o $(SF_LIB) $(LIBS) -o $(EXE)

obj_dir/Vcore_l1d_l1i__ALL.a : $(SV_SRC)
	$(VERILATOR) --x-assign unique --unroll-count 512 $(VFLAGS) -cc --prefix Vcore_l1d_l1i \
	  -y $(RTL)/common -y $(RTL)/es40 -y $(AXPCORE)/rtl +incdir+$(AXPCORE)/rtl \
	  lint.vlt $(RTL)/es40/es40_soc.sv $(AXPCORE)/rtl/alpha_fp.sv +define+PIPETRACE --top-module es40_soc
	$(MAKE) OPT_FAST="-O3 -flto" -C obj_dir -f Vcore_l1d_l1i.mk

es40_tb.o : es40_tb.cc $(ARM)/common/win_service.h obj_dir/Vcore_l1d_l1i__ALL.a
	$(CXX) -MMD $(CXXFLAGS) -c $< -o $@

core_%.o : $(AXPCORE)/sim/%.cc
	$(CXX) -MMD $(CXXFLAGS) -c $< -o $@
core_%.o : $(AXPCORE)/board/%.cc
	$(CXX) -MMD $(CXXFLAGS) -c $< -o $@

verilated.o : $(VERILATOR_INC)/verilated.cpp
	$(CXX) -MMD $(CXXFLAGS) -c $< -o $@

verilated_fst_c.o : $(VERILATOR_INC)/verilated_fst_c.cpp
	$(CXX) -MMD $(CXXFLAGS) -c $< -o $@

$(SF_LIB) :
	$(MAKE) -C $(SF_DIR)

-include $(OBJ:.o=.d)

clean :
	rm -rf $(EXE) *.o *.d obj_dir
