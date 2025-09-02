-- 币安热钱包监控查询
-- 地址：5tzFkiKscXHK5ZXCGbXZxdw7gTjjD1mBwuoFbhUvuAi9

-- 1. 实时监控：最新 20 笔交易
SELECT 
    block_timestamp,
    direction,
    CASE 
        WHEN direction = 'OUT' THEN to_address
        ELSE from_address
    END as counterparty,
    amount,
    token_type,
    tx_signature
FROM token_transfers
ORDER BY block_timestamp DESC
LIMIT 20;

-- 2. 统计：过去 1 小时流入流出
SELECT 
    direction,
    token_type,
    COUNT(*) as tx_count,
    SUM(amount) as total_volume,
    AVG(amount) as avg_amount,
    MAX(amount) as max_amount
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '1 hour'
GROUP BY direction, token_type
ORDER BY direction, total_volume DESC;

-- 3. 大额交易监控（> 10000 USDC 或 > 100 SOL）
SELECT 
    block_timestamp,
    direction,
    amount,
    token_type,
    CASE 
        WHEN direction = 'OUT' THEN to_address
        ELSE from_address
    END as counterparty,
    tx_signature
FROM token_transfers
WHERE (token_type = 'USDC' AND amount > 10000)
   OR (token_type = 'SOL' AND amount > 100)
   OR (token_type = 'USDT' AND amount > 10000)
ORDER BY block_timestamp DESC
LIMIT 50;

-- 4. 实时流速：每分钟交易量
SELECT 
    DATE_TRUNC('minute', block_timestamp) as minute,
    COUNT(*) as tx_count,
    COUNT(CASE WHEN direction = 'IN' THEN 1 END) as in_count,
    COUNT(CASE WHEN direction = 'OUT' THEN 1 END) as out_count,
    SUM(CASE WHEN token_type = 'USDC' THEN amount ELSE 0 END) as usdc_volume,
    SUM(CASE WHEN token_type = 'SOL' THEN amount ELSE 0 END) as sol_volume
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '10 minutes'
GROUP BY DATE_TRUNC('minute', block_timestamp)
ORDER BY minute DESC;

-- 5. 热门交易对手（过去 24 小时）
WITH counterparties AS (
    SELECT 
        CASE 
            WHEN direction = 'OUT' THEN to_address
            ELSE from_address
        END as address,
        COUNT(*) as tx_count,
        SUM(amount) as total_volume,
        token_type
    FROM token_transfers
    WHERE block_timestamp > NOW() - INTERVAL '24 hours'
    GROUP BY 
        CASE 
            WHEN direction = 'OUT' THEN to_address
            ELSE from_address
        END,
        token_type
)
SELECT 
    address,
    token_type,
    tx_count,
    ROUND(total_volume::numeric, 2) as volume
FROM counterparties
WHERE tx_count > 10
ORDER BY tx_count DESC
LIMIT 20;

-- 6. 资金净流动（过去 1 小时）
SELECT 
    token_type,
    SUM(CASE WHEN direction = 'IN' THEN amount ELSE 0 END) as total_in,
    SUM(CASE WHEN direction = 'OUT' THEN amount ELSE 0 END) as total_out,
    SUM(CASE WHEN direction = 'IN' THEN amount ELSE -amount END) as net_flow
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '1 hour'
GROUP BY token_type
ORDER BY ABS(net_flow) DESC;

-- 7. 交易频率趋势（过去 6 小时）
SELECT 
    DATE_TRUNC('hour', block_timestamp) as hour,
    COUNT(*) as tx_count,
    COUNT(DISTINCT CASE WHEN direction = 'OUT' THEN to_address ELSE from_address END) as unique_addresses
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '6 hours'
GROUP BY DATE_TRUNC('hour', block_timestamp)
ORDER BY hour DESC;

-- 8. 检查数据同步状态
SELECT 
    'Binance Monitor' as monitor,
    MIN(block_timestamp) as earliest_record,
    MAX(block_timestamp) as latest_record,
    NOW() - MAX(block_timestamp) as delay,
    COUNT(*) as total_records,
    COUNT(DISTINCT tx_signature) as unique_txs
FROM token_transfers;

-- 9. 实时告警：异常大额（用于监控）
SELECT 
    NOW() as check_time,
    block_timestamp,
    direction,
    amount,
    token_type,
    CASE 
        WHEN amount > 1000000 THEN '🚨🚨🚨 百万级'
        WHEN amount > 100000 THEN '🚨🚨 十万级'
        WHEN amount > 10000 THEN '🚨 万级'
        ELSE '💰 千级'
    END as alert_level,
    tx_signature
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '5 minutes'
  AND ((token_type IN ('USDC', 'USDT') AND amount > 10000)
    OR (token_type = 'SOL' AND amount > 100))
ORDER BY amount DESC;

-- 10. 今日总结
SELECT 
    'Today Summary' as report,
    COUNT(*) as total_transactions,
    COUNT(DISTINCT CASE WHEN direction = 'OUT' THEN to_address ELSE from_address END) as unique_addresses,
    SUM(CASE WHEN token_type = 'USDC' THEN amount ELSE 0 END) as usdc_volume,
    SUM(CASE WHEN token_type = 'SOL' THEN amount ELSE 0 END) as sol_volume,
    SUM(CASE WHEN token_type = 'USDT' THEN amount ELSE 0 END) as usdt_volume,
    MAX(CASE WHEN token_type = 'USDC' THEN amount END) as max_usdc,
    MAX(CASE WHEN token_type = 'SOL' THEN amount END) as max_sol
FROM token_transfers
WHERE DATE(block_timestamp) = CURRENT_DATE;
