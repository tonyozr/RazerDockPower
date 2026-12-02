#include <os/log.h>
#include <DriverKit/IOLib.h>

#include "RazerDockPowerDriver.h"

kern_return_t
IMPL(RazerDockPowerDriver, Start)
{
    kern_return_t ret = Start(provider, SUPERDISPATCH);
    os_log(OS_LOG_DEFAULT, "RazerDockPowerDriver: Start = 0x%x", ret);
    return ret;
}
