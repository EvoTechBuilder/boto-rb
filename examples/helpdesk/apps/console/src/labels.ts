import type { TicketInputSchema, TicketSchema } from "./api/tickets/types";

export const STATUS_LABEL: Record<TicketSchema["status"], string> = {
  open: "Aberto",
  in_progress: "Em atendimento",
  closed: "Fechado",
};

export const PRIORITY_LABEL: Record<TicketInputSchema["priority"], string> = {
  low: "Baixa",
  normal: "Normal",
  high: "Alta",
};

export const ROLE_LABEL: Record<string, string> = {
  customer: "Cliente",
  agent: "Atendente",
};
