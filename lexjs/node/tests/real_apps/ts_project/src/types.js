"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.Repository = exports.Priority = void 0;
var Priority;
(function (Priority) {
    Priority[Priority["Low"] = 1] = "Low";
    Priority[Priority["Medium"] = 2] = "Medium";
    Priority[Priority["High"] = 3] = "High";
})(Priority || (exports.Priority = Priority = {}));
class Repository {
    items = new Map();
    add(item) {
        this.items.set(item.id, item);
    }
    get(id) {
        return this.items.get(id);
    }
    all() {
        return Array.from(this.items.values());
    }
    filter(fn) {
        return this.all().filter(fn);
    }
    async findAsync(id) {
        return Promise.resolve(this.items.get(id));
    }
}
exports.Repository = Repository;
