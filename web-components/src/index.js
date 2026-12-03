import { registerDataRow, DataRowElement } from './elements/data-row.js';
import { registerDataColumn, DataColumnElement } from './elements/data-column.js';
import { registerMoneyInput, MoneyInputElement } from './elements/money-input.js';
import { registerBusinessDate, BusinessDateElement } from './elements/business-date.js';
import { registerControlledLookup, ControlledLookupElement } from './elements/controlled-lookup.js';
import { registerDataForm, DataFormElement } from './elements/data-form.js';
import { registerTransactionSubmit, TransactionSubmitElement } from './elements/transaction-submit.js';
import { registerDataGrid, DataGridElement } from './elements/data-grid.js';
import { registerSplitPane, SplitPaneElement } from './elements/split-pane.js';
import { registerExecutionPlan, ExecutionPlanElement } from './elements/execution-plan.js';
import { registerAiSqlChat, AiSqlChatElement } from './elements/ai-sql-chat.js';

export function registerAll() {
  registerDataRow();
  registerDataColumn();
  registerMoneyInput();
  registerBusinessDate();
  registerControlledLookup();
  registerDataForm();
  registerTransactionSubmit();
  registerDataGrid();
  registerSplitPane();
  registerExecutionPlan();
  registerAiSqlChat();
}

// Auto-register when imported directly via <script type="module"> or importmap.
if (typeof customElements !== 'undefined') {
  registerAll();
}

export {
  DataRowElement,
  DataColumnElement,
  MoneyInputElement,
  BusinessDateElement,
  ControlledLookupElement,
  DataFormElement,
  TransactionSubmitElement,
  DataGridElement,
  SplitPaneElement,
  ExecutionPlanElement,
  AiSqlChatElement,
};
