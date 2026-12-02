export interface AddressSchema {
  street: string;
  zip?: string;
}

export interface OrderSchema {
  id: string;
  status: "paid" | "open";
  total: string;
  placed_on: string;
  placed_at: string;
  paid: boolean;
  quantity: number;
  weight: number;
  tags?: string[];
  address: AddressSchema;
  payload?: unknown;
}
