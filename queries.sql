-- Goldsky Solana 数据查询示例

-- 1. 查看最新的 10 笔转账
SELECT 
    block_timestamp,
    from_address,
    to_address,
    amount,
    token_type,
    tx_signature
FROM token_transfers
ORDER BY block_timestamp DESC
LIMIT 10;

-- 2. 查看过去 1 小时的大额转账（> 1000）
SELECT 
    block_timestamp,
    from_address,
    to_address,
    amount,
    token_type,
    tx_signature
FROM token_transfers
WHERE is_large_transfer = true
  AND block_timestamp > NOW() - INTERVAL '1 hour'
ORDER BY amount DESC;

-- 3. 统计今天的转账情况
SELECT 
    token_type,
    COUNT(*) as transfer_count,
    SUM(amount) as total_volume,
    AVG(amount) as avg_amount,
    MAX(amount) as max_amount,
    MIN(amount) as min_amount
FROM token_transfers
WHERE DATE(block_timestamp) = CURRENT_DATE
GROUP BY token_type
ORDER BY total_volume DESC;

-- 4. 查找特定地址的所有交易
-- 替换下面的地址为你要查询的地址
SELECT 
    block_timestamp,
    CASE 
        WHEN from_address = 'YOUR_ADDRESS_HERE' THEN '发送'
        ELSE '接收'
    END as direction,
    CASE 
        WHEN from_address = 'YOUR_ADDRESS_HERE' THEN to_address
        ELSE from_address
    END as counterparty,
    amount,
    token_type,
    tx_signature
FROM token_transfers
WHERE from_address = 'YOUR_ADDRESS_HERE' 
   OR to_address = 'YOUR_ADDRESS_HERE'
ORDER BY block_timestamp DESC;

-- 5. 查看 USDC 转账排行榜（过去 24 小时）
SELECT 
    from_address,
    COUNT(*) as transfer_count,
    SUM(amount) as total_sent
FROM token_transfers
WHERE token_type = 'USDC'
  AND block_timestamp > NOW() - INTERVAL '24 hours'
GROUP BY from_address
ORDER BY total_sent DESC
LIMIT 20;

-- 6. 每小时转账趋势（过去 24 小时）
SELECT 
    DATE_TRUNC('hour', block_timestamp) as hour,
    COUNT(*) as transfer_count,
    SUM(amount) as total_volume
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '24 hours'
GROUP BY DATE_TRUNC('hour', block_timestamp)
ORDER BY hour DESC;

-- 7. 识别潜在的鲸鱼地址（大额转账频繁的地址）
WITH whale_activity AS (
    SELECT 
        from_address as address,
        COUNT(*) as send_count,
        SUM(amount) as total_sent,
        0 as receive_count,
        0 as total_received
    FROM token_transfers
    WHERE is_large_transfer = true
      AND block_timestamp > NOW() - INTERVAL '7 days'
    GROUP BY from_address
    
    UNION ALL
    
    SELECT 
        to_address as address,
        0 as send_count,
        0 as total_sent,
        COUNT(*) as receive_count,
        SUM(amount) as total_received
    FROM token_transfers
    WHERE is_large_transfer = true
      AND block_timestamp > NOW() - INTERVAL '7 days'
    GROUP BY to_address
)
SELECT 
    address,
    SUM(send_count) as sends,
    SUM(receive_count) as receives,
    SUM(total_sent) as sent_volume,
    SUM(total_received) as received_volume,
    SUM(total_sent) + SUM(total_received) as total_volume
FROM whale_activity
GROUP BY address
HAVING SUM(send_count) + SUM(receive_count) > 10  -- 至少 10 笔大额交易
ORDER BY total_volume DESC
LIMIT 50;

-- 8. 检查数据同步状态
SELECT 
    MIN(block_timestamp) as earliest_record,
    MAX(block_timestamp) as latest_record,
    COUNT(*) as total_records,
    COUNT(DISTINCT from_address) as unique_senders,
    COUNT(DISTINCT to_address) as unique_receivers,
    COUNT(DISTINCT token_type) as token_types
FROM token_transfers;

-- 9. 代币分布统计
SELECT 
    token_type,
    COUNT(*) as transfer_count,
    COUNT(DISTINCT from_address) as unique_senders,
    COUNT(DISTINCT to_address) as unique_receivers,
    ROUND(AVG(amount)::numeric, 2) as avg_amount,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY amount)::numeric, 2) as median_amount,
    ROUND(MAX(amount)::numeric, 2) as max_amount
FROM token_transfers
WHERE block_timestamp > NOW() - INTERVAL '24 hours'
GROUP BY token_type
ORDER BY transfer_count DESC;

-- 10. 实时监控大额异动（用于告警）
SELECT 
    block_timestamp,
    from_address,
    to_address,
    amount,
    token_type,
    tx_signature,
    CASE 
        WHEN amount > 10000 THEN '🚨 巨额'
        WHEN amount > 5000 THEN '⚠️ 大额'
        ELSE '💰 普通大额'
    END as alert_level
FROM token_transfers
WHERE is_large_transfer = true
  AND block_timestamp > NOW() - INTERVAL '5 minutes'
ORDER BY amount DESC;
