// Zyxdrasil for Linux: stand-in for norns' hardware/i2c.cc.
//
// On a norns, i2c sets the headphone amplifier's gain and reads which audio board it has.
// A computer's sound goes through PipeWire, whose volume is the desktop's: nothing is
// opened here. adc_rev 0 is what norns reports when it can't tell the board.

#include "i2c.h"

void i2c_init(void) {}
void i2c_deinit(void) {}

void i2c_hp(int level) { (void)level; }

int adc_rev(void) { return 0; }
