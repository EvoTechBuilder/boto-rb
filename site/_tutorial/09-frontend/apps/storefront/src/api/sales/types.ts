export interface OrderInputSchema {
  product_id: number;
  quantity: number;
}

export interface OrderSchema {
  id: number;
  product_id: number;
  quantity: number;
}

export interface Problem {
  type: string;
  title: string;
  status: number;
  detail?: string;
  errors?: Array<{ param?: string; message?: string }>;
}

export interface ProductInputSchema {
  name: string;
  price: string;
}

export interface ProductSchema {
  id: number;
  name: string;
  price: string;
}
