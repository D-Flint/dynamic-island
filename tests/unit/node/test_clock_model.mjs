// Verifies clock-host/Model.js calendar math, ISO week numbers, format ring/tick timing,
// life/year progress clamping, and structural invariants across 2,604 month grids.
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const clock = createRequire(import.meta.url)("../../../clock-host/Model.js");

// Verify ISO week edge cases, leap/century year lengths, and month stepping across year boundaries.
assert.equal(clock.isoWeek(2021, 0, 1), 53);
assert.equal(clock.isoWeek(2021, 0, 4), 1);
assert.equal(clock.isoWeek(2024, 11, 30), 1);
assert.equal(clock.daysInYear(2024), 366);
assert.equal(clock.daysInYear(2100), 365);
assert.deepEqual(clock.stepMonth(2024, 0, -1), { year: 2023, month: 11 });
assert.deepEqual(clock.stepMonth(2024, 11, 1), { year: 2025, month: 0 });
// Verify week start normalization/toggling, birth-year/age parsing, and progress percentage bounds.
assert.equal(clock.normalizedWeekStart("Sunday", 1), 0);
assert.equal(clock.normalizedWeekStart("invalid", "sat"), 6);
assert.deepEqual(clock.weekdayOrder(6), [6, 0, 1, 2, 3, 4, 5]);
assert.equal(clock.toggledWeekStart(1), 0);
assert.equal(clock.toggledWeekStart(6), 1);
assert.equal(clock.parseBirthYear("1900", 2026), 0);
assert.equal(clock.ageFromBirthYear("2000", 2026), 26);
assert.equal(clock.parseAge("-1"), 0);
assert.equal(clock.parseLifeExpectancy("nonsense"), 90);
assert.equal(clock.lifeProgressPercent(45, 90), 50);
assert.equal(clock.lifeProgressPercent(100, 90), 100);
assert.equal(clock.yearProgressPercent(2024, 0, 1), 0);
// Verify seconds detection (ignoring quoted literals), format ring deduplication, and tick alignment.
assert.equal(clock.clockNeedsSeconds("'seconds' HH:mm"), false);
assert.equal(clock.clockNeedsSeconds("HH:mm:ss"), true);
assert.deepEqual(clock.clockFormatRing("custom", "alternate", ["HH:mm", "HH:mm"]), ["HH:mm", "alternate", "custom"]);
assert.equal(clock.nextClockFormat(["a", "b"], "b"), "a");
assert.equal(clock.msUntilNextTick(60000, 60000), 60000);
assert.equal(clock.msUntilNextTick(60999, 1000), 1);

// Exhaustively verify 6x7 calendar grid continuity, weekday start, and today/inMonth counts across 2000-2030.
for (let year = 2000; year <= 2030; year++) {
  for (let month = 0; month < 12; month++) {
    for (let start = 0; start < 7; start++) {
      const weeks = clock.monthGrid(year, month, start, `${year}-${String(month + 1).padStart(2, "0")}-01`);
      const days = weeks.flatMap(week => week.days);
      assert.equal(days.length, 42);
      assert.equal(days[0].weekday, start);
      assert.equal(days.filter(day => day.today).length, 1);
      assert.equal(days.filter(day => day.inMonth).length, new Date(Date.UTC(year, month + 1, 0)).getUTCDate());
      for (let i = 1; i < days.length; i++) {
        assert.equal(Date.parse(days[i].key) - Date.parse(days[i - 1].key), 86400000);
      }
    }
  }
}
console.log("PASS: clock formatting, week/year boundaries, settings and 2,604 calendar grids");
