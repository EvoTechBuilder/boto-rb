export interface AccountSchema {
  id: number;
  name: string;
  email: string;
}

export interface BoardColumnSchema {
  id: number;
  name: string;
  position: number;
  cards: CardSchema[];
}

export interface BoardInputSchema {
  name: string;
}

export interface BoardSchema {
  id: number;
  name: string;
}

export interface BoardStateSchema {
  columns: BoardColumnSchema[];
}

export interface CardInputSchema {
  column_id: number;
  title: string;
  description?: string;
}

export interface CardMoveInputSchema {
  column_id: number;
  position: number;
}

export interface CardSchema {
  id: number;
  column_id: number;
  title: string;
  description?: string;
  position: number;
}

export interface CardSearchInputSchema {
  text: string;
  column_id?: number;
}

export interface ColumnInputSchema {
  name: string;
}

export interface ColumnSchema {
  id: number;
  name: string;
  position: number;
}

export interface DemoAccessSchema {
  role: string;
  login: string;
  password: string;
  where: string;
}

export interface LoginInputSchema {
  email: string;
  password: string;
}

export interface MemberInputSchema {
  email: string;
}

export interface PasswordChangeInputSchema {
  current_password: string;
  new_password: string;
}

export interface Problem {
  type: string;
  title: string;
  status: number;
  detail?: string;
  errors?: Array<{ param?: string; message?: string }>;
}

export interface RegisterInputSchema {
  name: string;
  email: string;
  password: string;
}

export interface SessionSchema {
  token: string;
  expires_in: number;
}
