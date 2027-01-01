#pragma once
using Tick = unsigned long long;
struct Timer {
    Tick start, frozen = 0, deadline = 0, until = 0, next = 0;
    int minutes = 60, daily = -1, lastDay = 0;
    bool paused = false, notified = false;
    explicit Timer(Tick now) : start(now) {}
    void reset(Tick now) {
        start = now;
        deadline = until = 0;
        paused = notified = false;
    }
    void toggle(Tick now) {
        if (paused) {
            start += now - frozen;
            if (deadline) deadline += now - frozen;
        } else {
            frozen = now;
            until = 0;
        }
        paused = !paused;
    }
    void countdown(Tick now, int seconds) {
        if (paused) toggle(now);
        deadline = now + seconds * 1000ULL;
        until = 0;
    }
    unsigned seconds(Tick now) const {
        if (paused) now = frozen;
        if (deadline) return now >= deadline ? 0 : unsigned((deadline - now + 999) / 1000);
        return unsigned((now - start) / 1000);
    }
    enum Event { Work = 1, Daily = 2, End = 4, Sound = 8 };
    int poll(Tick now, int day, int minute) {
        if (paused) return 0;
        int events = 0;
        if (deadline) {
            if (now >= deadline) { deadline = 0; events |= End; }
        } else if (!notified && seconds(now) >= minutes * 60u) {
            notified = true;
            events |= Work;
        }
        if (daily == minute && day != lastDay) {
            lastDay = day;
            events |= Daily;
        }
        if (events) { until = now + 30000; next = now; }
        if (now < until && now >= next) { next = now + 4000; events |= Sound; }
        return events;
    }
};