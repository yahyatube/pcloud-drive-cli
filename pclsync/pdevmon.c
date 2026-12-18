/*
   Copyright (c) 2013-2014 Anton Titov.

   Copyright (c) 2013-2014 pCloud Ltd.  All rights reserved.

   Redistribution and use in source and binary forms, with or without
   modification, are permitted provided that the following conditions
   are met: Redistributions of source code must retain the above
   copyright notice, this list of conditions and the following
   disclaimer.  Redistributions in binary form must reproduce the
   above copyright notice, this list of conditions and the following
   disclaimer in the documentation and/or other materials provided
   with the distribution.  Neither the name of pCloud Ltd nor the
   names of its contributors may be used to endorse or promote
   products derived from this software without specific prior written
   permission.

   THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
   "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
   LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS
   FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL pCloud
   Ltd BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
   EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
   PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
   PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY
   OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
   (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE
   USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH
   DAMAGE.
*/
#ifdef __APPLE__
#include <errno.h>
#include <fcntl.h>
#include <sys/event.h>
#include <sys/time.h>
#include <sys/types.h>
#else
#include <libudev.h>
#endif
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#include "pdevmon.h"
#include "plibs.h"
#include "plocalscan.h"
#include "prun.h"
#include "psynclib.h"
#include "ptimer.h"

#define DEV_MONITOR_ACTIVITY_TIMER_INT 20

static pthread_mutex_t devmon_mutex = PTHREAD_MUTEX_INITIALIZER;
static psync_timer_t devmon_activity_timer = NULL;

static void on_timer_activity(psync_timer_t timer, void *ptr) {
  (void)timer;
  (void)ptr;
  ptimer_stop(devmon_activity_timer);
  pthread_mutex_lock(&devmon_mutex);
  devmon_activity_timer = NULL;
  pthread_mutex_unlock(&devmon_mutex);
  psync_restat_sync_folders();
}

static void timer_start() {
  pthread_mutex_lock(&devmon_mutex);
  if (!devmon_activity_timer)
    devmon_activity_timer = ptimer_register(on_timer_activity, DEV_MONITOR_ACTIVITY_TIMER_INT, NULL);
  pthread_mutex_unlock(&devmon_mutex);
}

#ifdef __APPLE__
static void monitor_volumes_macos() {
  int kq = kqueue();
  if (kq == -1) {
    pdbg_logf(D_WARNING, "kqueue() failed for volume monitor: errno=%d", errno);
    return;
  }

  int vfd = open("/Volumes", O_EVTONLY);
  if (vfd == -1) {
    pdbg_logf(D_WARNING, "Failed to open /Volumes for monitoring: errno=%d", errno);
    close(kq);
    return;
  }

  struct kevent change;
  EV_SET(&change, vfd, EVFILT_VNODE, EV_ADD | EV_ENABLE | EV_CLEAR,
         NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB | NOTE_LINK, 0, NULL);

  if (kevent(kq, &change, 1, NULL, 0, NULL) == -1) {
    pdbg_logf(D_WARNING, "kevent register failed for /Volumes: errno=%d", errno);
    close(vfd);
    close(kq);
    return;
  }

  while (psync_do_run) {
    struct kevent ev;
    struct timespec ts = { 1, 0 };
    int ret = kevent(kq, NULL, 0, &ev, 1, &ts);
    if (ret > 0) {
      timer_start();
    } else if (ret == -1 && errno != EINTR) {
      pdbg_logf(D_WARNING, "kevent wait error on /Volumes: errno=%d", errno);
      sleep(1);
    }
  }

  close(vfd);
  close(kq);
}

static void proc_devmon() {
  pdbg_logf(D_NOTICE, "Waiting for macOS volume mount/unmount events");
  monitor_volumes_macos();
}
#else
static void enum_devices(struct udev *udev, device_event event) {
  timer_start();
}

static void monitor_usb() {
  struct udev *udev;
  struct udev_device *dev;
  struct udev_monitor *mon;
  int fd;

  udev = udev_new();
  if (!udev) {
    pdbg_logf(D_WARNING, "Can't create udev\n");
    return;
  }
  mon = udev_monitor_new_from_netlink(udev, "udev");
  udev_monitor_filter_add_match_subsystem_devtype(mon, "usb", NULL);
  udev_monitor_enable_receiving(mon);
  fd = udev_monitor_get_fd(mon);
  while (psync_do_run) {
    fd_set fds;
    struct timeval tv;
    int ret;
    FD_ZERO(&fds);
    FD_SET(fd, &fds);
    tv.tv_sec = 0;
    tv.tv_usec = 250 * 1000;
    ret = select(fd + 1, &fds, NULL, NULL, &tv);
    if (ret > 0 && FD_ISSET(fd, &fds)) {
      dev = udev_monitor_receive_device(mon);
      if (dev) {
        enum_devices(udev, Dev_Event_arrival);
        udev_device_unref(dev);
      }
    }
  }
  udev_monitor_unref(mon);
  udev_unref(udev);
  return;
}

static void proc_devmon() {
  pdbg_logf(D_NOTICE, "Waiting for USB devices connect/disconnect events");
  monitor_usb();
}
#endif

void pdevmon_init() {
  prun_thread("device monitor thread", proc_devmon);
}
