// SPDX-License-Identifier: GPL-3.0-or-later
// tessera-apphost: the prewarmed host that becomes the next Kit app (apprunner.h, runHost).
#include "apprunner.h"

int main(int argc, char **argv)
{
    return tessera::runHost(argc, argv);
}
