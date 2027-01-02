"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.TaskManager = void 0;
exports.formatTask = formatTask;
const types_1 = require("./types");
class TaskManager {
    repo = new types_1.Repository();
    nextId = 1;
    create(title, priority, tag) {
        const task = {
            id: this.nextId++,
            title,
            priority,
            done: false,
            meta: { tag },
        };
        this.repo.add(task);
        return task;
    }
    complete(id) {
        const t = this.repo.get(id);
        if (!t)
            return false;
        t.done = true;
        return true;
    }
    async summary() {
        const all = this.repo.all();
        const first = await this.repo.findAsync(1);
        void first;
        return {
            total: all.length,
            done: all.filter((t) => t.done).length,
            high: all.filter((t) => t.priority === types_1.Priority.High).length,
        };
    }
}
exports.TaskManager = TaskManager;
function formatTask(t) {
    const status = t.done ? "[x]" : "[ ]";
    const tag = t.meta?.tag ?? "none";
    return `${status} #${t.id} (${types_1.Priority[t.priority]}) ${t.title} [${tag}]`;
}
