const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const test = require("node:test");

const source = fs.readFileSync(path.join(__dirname, "../../main/resources/static/app.js"), "utf8");

function dashboard(rows) {
  const context = vm.createContext({
    window: { addEventListener() {} },
    document: { getElementById() {} },
    localStorage: { getItem: () => "1" },
    rows
  });
  vm.runInContext(source, context);
  return vm.runInContext(`
    state.vehicles = [{id: 1}, {id: 2}];
    state.fuelRecords = rows.map(([mileage, liters], id) =>
      ({ id, vehicleId: 1, date: "2026-01-01", mileage, liters })).reverse();
    state.fuelRecords.push({id: 99, vehicleId: 2, mileage: 9999, liters: 99});
    calculateDashboardStats();
  `, context);
}

test("exclude the first fill and order same-day records by id", () => {
  assert.equal(dashboard([[3, 7], [200, 6]]).averageConsumption.toFixed(2), "3.05");
  assert.equal(dashboard([[0, 7], [100, 6], [400, 9]]).averageConsumption, 3.75);
});

test("only the trend is limited to ten intervals", () => {
  const rows = Array.from({length: 12}, (_, i) => [100 * i, i === 1 ? 13 : 2]);
  const stats = dashboard(rows);
  assert.equal(stats.averageConsumption, 3);
  assert.equal(stats.trend.length, 10);
  assert.equal(stats.latestConsumption, 2);
  assert.equal(stats.latestMileageDelta, 100);
});

test("no positive mileage span", () => {
  for (const rows of [[], [[1, 7]], [[1, 7], [1, 6]], [[5, 7], [1, 6]]]) {
    assert.equal(dashboard(rows).averageConsumption, 0);
  }
});
