create table accounts (
    number varchar(6) primary key,
    holder text not null,
    balance bigint not null check (balance >= 0)
);
insert into accounts values
    ('100001', 'Aruna Putri', 12500000),
    ('100002', 'Dimas Bima', 3750000),
    ('100003', 'Citra Dewi', 8000000);

create table transfers (
    id uuid primary key,
    sender varchar(6) not null references accounts,
    recipient varchar(6) not null references accounts,
    amount bigint not null check (amount > 0),
    status text not null check (status in ('PENDING','REVIEW','BLOCKED','INSUFFICIENT','POSTED')),
    created_at timestamptz not null default now(),
    check (sender <> recipient)
);
create index transfer_history on transfers (created_at desc);
create table entries (
    transfer_id uuid not null references transfers,
    account varchar(6) not null references accounts,
    delta bigint not null check (delta <> 0),
    primary key (transfer_id, account)
);
