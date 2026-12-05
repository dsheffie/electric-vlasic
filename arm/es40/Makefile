# es40_arm: the ARM side of the Electric Vlasic ES40 on the Ultra96-v2 (build on the board).
# The board model is axpcore's es40_board_t; the window protocol is
# arm/common/win_service.h, shared with sim/es40's es40_tb.  Driver (the S00_AXI
# register mapping) is naive-driver-for-rv64-on-ultra96v2, as Kodiak's.
AXPCORE ?= ../../axpcore
DRV ?= ../../ultra96v2_driver
CXX ?= g++
OPT = -O2
CXXFLAGS = -std=c++17 -g $(OPT) -I. -I../common -I$(AXPCORE)/sim -I$(AXPCORE)/board -I$(DRV) -MMD
LIBS = -lboost_program_options -lX11 -lpthread
OBJ = es40_arm.o driver.o es40_board.o sym810.o s3vga.o axfb.o vnc.o scsi_disk.o loadelf.o x_display.o

es40_arm: $(OBJ)
	$(CXX) $(CXXFLAGS) $(OBJ) $(LIBS) -o $@

%.o: %.cc
	$(CXX) $(CXXFLAGS) -c $<
%.o: $(AXPCORE)/sim/%.cc
	$(CXX) $(CXXFLAGS) -c $<
%.o: $(AXPCORE)/board/%.cc
	$(CXX) $(CXXFLAGS) -c $<
%.o: $(DRV)/%.cc
	$(CXX) $(CXXFLAGS) -c $<

-include $(OBJ:.o=.d)

clean:
	rm -f es40_arm *.o *.d
