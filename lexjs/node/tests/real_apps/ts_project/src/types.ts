export enum Priority {
  Low = 1,
  Medium = 2,
  High = 3,
}

export interface Task<T = unknown> {
  id: number;
  title: string;
  priority: Priority;
  done: boolean;
  meta?: T;
}

export type FilterFn<T> = (item: T) => boolean;

export class Repository<T extends { id: number }> {
  private items: Map<number, T> = new Map();

  add(item: T): void {
    this.items.set(item.id, item);
  }

  get(id: number): T | undefined {
    return this.items.get(id);
  }

  all(): T[] {
    return Array.from(this.items.values());
  }

  filter(fn: FilterFn<T>): T[] {
    return this.all().filter(fn);
  }

  async findAsync(id: number): Promise<T | undefined> {
    return Promise.resolve(this.items.get(id));
  }
}
