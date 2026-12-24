export interface AttachmentInputSchema {
  file: Blob;
}

export interface AttachmentSchema {
  id: number;
  ticket_id: number;
  author_id: number;
  filename: string;
  content_type: string;
  size: number;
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

export interface MessageInputSchema {
  text: string;
}

export interface MessageSchema {
  id: number;
  ticket_id: number;
  author_id: number;
  text: string;
}

export interface Problem {
  type: string;
  title: string;
  status: number;
  detail?: string;
  errors?: Array<{ param?: string; message?: string }>;
}

export interface QueueStateSchema {
  items: TicketSchema[];
}

export interface SessionSchema {
  token: string;
  expires_in: number;
}

export interface StatusInputSchema {
  status: "open" | "in_progress" | "closed";
}

export interface TicketInputSchema {
  subject: string;
  priority: "low" | "normal" | "high";
  text: string;
}

export interface TicketSchema {
  id: number;
  subject: string;
  status: "open" | "in_progress" | "closed";
  priority: "low" | "normal" | "high";
  customer_id: number;
  agent_id?: number;
  opened_at: string;
  due_at: string;
}

export interface TicketStateSchema {
  ticket: TicketSchema;
  messages: MessageSchema[];
}

export interface TypingInputSchema {
  active: boolean;
}

export interface TypingSchema {
  user_id: number;
  active: boolean;
}
