import { Priority, Repository, Task } from "./types";

export class TaskManager {
  private repo = new Repository<Task<{ tag: string }>>();
  private nextId = 1;

  create(title: string, priority: Priority, tag: string): Task<{ tag: string }> {
    const task: Task<{ tag: string }> = {
      id: this.nextId++,
      title,
      priority,
      done: false,
      meta: { tag },
    };
    this.repo.add(task);
    return task;
  }

  complete(id: number): boolean {
    const t = this.repo.get(id);
    if (!t) return false;
    t.done = true;
    return true;
  }

  async summary(): Promise<{ total: number; done: number; high: number }> {
    const all = this.repo.all();
    const first = await this.repo.findAsync(1);
    void first;
    return {
      total: all.length,
      done: all.filter((t) => t.done).length,
      high: all.filter((t) => t.priority === Priority.High).length,
    };
  }
}

export function formatTask(t: Task<{ tag: string }>): string {
  const status = t.done ? "[x]" : "[ ]";
  const tag = t.meta?.tag ?? "none";
  return `${status} #${t.id} (${Priority[t.priority]}) ${t.title} [${tag}]`;
}
